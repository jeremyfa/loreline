"""Loreline - interactive fiction scripting language."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable, List, Optional

from . import _core


# -- Types ----------------------------------------------------------------

@dataclass
class TextTag:
    """A tag embedded in text content, used for styling or other purposes."""

    value: str
    """The value or name of the tag."""

    offset: int
    """Where the tag appears in the text, in characters from its start, the
    same on every target. Python strings count characters too, so
    ``text[:tag.offset]`` is the text before the tag."""

    closing: bool
    """Whether this is a closing tag."""


@dataclass
class ChoiceOption:
    """A choice option presented to the player."""

    text: str
    """The text of the choice option."""

    tags: List[TextTag]
    """Any tags associated with the choice text."""

    enabled: bool
    """Whether this choice option is currently enabled."""


# -- Type aliases for callbacks -------------------------------------------

DialogueHandler = Callable[["Interpreter", Optional[str], str, List[TextTag], Callable[[], None]], None]
"""Called when dialogue text should be displayed.

Args:
    interpreter: The interpreter instance.
    character: The character speaking (None for narrator text).
    text: The text content to display.
    tags: Any tags in the text.
    advance: Function to call when the text has been displayed.
"""

ChoiceHandler = Callable[["Interpreter", List[ChoiceOption], Callable[[int], None]], None]
"""Called when the player needs to make a choice.

Args:
    interpreter: The interpreter instance.
    options: The available choice options.
    select: Function to call with the index of the selected option.
"""

FinishHandler = Callable[["Interpreter"], None]
"""Called when script execution completes.

Args:
    interpreter: The interpreter instance.
"""

ImportsFileHandler = Callable[[str, Callable[[str], None]], None]
"""Called to load an imported file.

Args:
    path: The path of the file to load.
    callback: Function to call with the loaded file content.
"""


# -- Internal helpers -----------------------------------------------------

def _wrap_tag(tag: _core.loreline_TextTag) -> TextTag:
    """Convert an internal TextTag to the public type."""
    return TextTag(value=tag.value, offset=tag.offset, closing=tag.closing)


def _wrap_tags(tags: list) -> List[TextTag]:
    """Convert a list of internal TextTags to public types."""
    if tags is None:
        return []
    return [_wrap_tag(t) for t in tags]


def _wrap_option(opt: _core.loreline_ChoiceOption) -> ChoiceOption:
    """Convert an internal ChoiceOption to the public type."""
    return ChoiceOption(
        text=opt.text,
        tags=_wrap_tags(opt.tags),
        enabled=opt.enabled,
    )


def _wrapper_for(interp):
    """Return the single Interpreter wrapper bound to a raw core interpreter.

    The wrapper is cached on the interpreter's own ``wrapper`` field so the exact
    same instance is reused for every callback and custom-function call (and is
    the object returned by ``play``/``resume``). Its lifetime is tied to the
    interpreter, so there is no global cache to leak.
    """
    if interp is None:
        return None
    wrapper = interp.wrapper
    if wrapper is None:
        wrapper = Interpreter(interp)
        interp.wrapper = wrapper
    return wrapper


def _wrap_functions(functions):
    """Adapt custom functions to the documented ``(interpreter, args)`` signature.

    The core passes the raw interpreter followed by the script arguments as an
    array; convert the interpreter to its Python wrapper here.
    """
    if functions is None:
        return None
    wrapped = {}
    for name, fn in functions.items():
        def make(fn):
            def call(interp, args):
                return fn(_wrapper_for(interp), args)
            return call
        wrapped[name] = make(fn)
    # The functions map is a DynamicAccess on the Haxe side, so it must be an
    # _hx_AnonObject (Reflect.fields does not see a plain dict's keys).
    return _core._hx_AnonObject(wrapped)


def _make_dialogue_bridge(handle_dialogue: DialogueHandler) -> Callable:
    """Wrap a public DialogueHandler to bridge internal types."""
    def bridge(interp, character, text, tags, advance):
        handle_dialogue(_wrapper_for(interp), character, text, _wrap_tags(tags), advance)
    return bridge


def _make_choice_bridge(handle_choice: ChoiceHandler) -> Callable:
    """Wrap a public ChoiceHandler to bridge internal types."""
    def bridge(interp, options, select):
        wrapped_options = [_wrap_option(o) for o in options]
        handle_choice(_wrapper_for(interp), wrapped_options, select)
    return bridge


def _make_finish_bridge(handle_finish: FinishHandler) -> Callable:
    """Wrap a public FinishHandler to bridge internal types."""
    def bridge(interp):
        handle_finish(_wrapper_for(interp))
    return bridge


def _child_bridges(handle_dialogue, handle_choice, handle_finish):
    """Bridges for a spawned child. A missing handler stays None so the core
    reuses the (already bridged) handler of the parent interpreter."""
    return (
        _make_dialogue_bridge(handle_dialogue) if handle_dialogue is not None else None,
        _make_choice_bridge(handle_choice) if handle_choice is not None else None,
        _make_finish_bridge(handle_finish) if handle_finish is not None else None,
    )


# -- Node -----------------------------------------------------------------

class Node:
    """Base class for Loreline AST nodes.

    Provides access to the node type, unique ID, and JSON export.
    """

    def __init__(self, _internal: Any) -> None:
        self._internal = _internal

    @property
    def type(self) -> str:
        """The type of this node (e.g. ``"Script"``, ``"Beat"``, ``"Text"``)."""
        return self._internal.type()

    @property
    def line(self) -> int:
        """The line number in the source code where this node appears (1-based)."""
        return self._internal.pos.line

    @property
    def column(self) -> int:
        """The column in the source code where this node appears (1-based), in characters (code points), as Python strings count."""
        return self._internal.pos.column

    @property
    def offset(self) -> int:
        """The offset from the start of the source code, in characters (code points): an index into the source as a Python string."""
        return self._internal.pos.offset

    @property
    def length(self) -> int:
        """The length of the source text span this node represents."""
        return self._internal.pos.length

    def node_id_to_string(self) -> str:
        """Return the human-readable node ID string (e.g. ``'1.0.0.0'``)."""
        return self._internal.id.toString()

    def to_json(self, pretty: bool = False) -> str:
        """Export this node as a JSON string.

        Args:
            pretty: Whether to format with indentation and line breaks.

        Returns:
            A JSON string representation of the node tree.
        """
        return _core.loreline_Json.stringify(self._internal.toJson(), pretty)

    @staticmethod
    def from_json(json_str: str) -> "Node":
        """Reconstruct a Node from a JSON string.

        Args:
            json_str: A JSON string (as returned by ``to_json()``).

        Returns:
            The reconstructed Node.
        """
        parsed = _core.loreline_Json.parse(json_str)
        internal = _core.loreline_Node.fromJson(parsed)
        return Node(internal)


# -- Script ---------------------------------------------------------------

class Script(Node):
    """A parsed Loreline script AST.

    Obtain via ``Loreline.parse()``. Pass to ``Loreline.play()`` or
    ``Loreline.resume()`` to execute.
    """

    def __init__(self, _internal: Any) -> None:
        super().__init__(_internal)

    def get_metadata_field(self, name: str) -> Any:
        """Get a field of the story's metadata block, like its title, author or IFID.

        Values have the same types as state fields.

        Args:
            name: The field name to retrieve.

        Returns:
            The field value, or None if the block doesn't give it.
        """
        return self._internal.getMetadataField(name)

    @staticmethod
    def from_json(json_str: str) -> "Script":
        """Reconstruct a Script from a JSON string.

        Args:
            json_str: A JSON string (as returned by ``to_json()``).

        Returns:
            The reconstructed Script.
        """
        parsed = _core.loreline_Json.parse(json_str)
        internal = _core.loreline_Script.fromJson(parsed)
        return Script(internal)


# -- Interpreter ----------------------------------------------------------

class Interpreter:
    """A running Loreline script interpreter.

    Provides methods to save/restore state and access character and state data.
    """

    def __init__(self, _internal: Any) -> None:
        self._internal = _internal

    def save(self) -> Any:
        """Save the current interpreter state.

        Returns an opaque save-data object that can be passed to
        ``Loreline.resume()`` or ``Interpreter.restore()`` later.
        """
        return self._internal.save()

    def restore(self, save_data: Any) -> None:
        """Restore the interpreter to a previously saved state.

        Args:
            save_data: The opaque save-data object from ``save()``.
        """
        self._internal.restore(save_data)

    def resume(self) -> None:
        """Resume execution after restoring state."""
        self._internal.resume()

    @property
    def key(self) -> Optional[str]:
        """Key of this interpreter when it was spawned from another one, None for a root interpreter."""
        return self._internal.key

    def is_root(self) -> bool:
        """Whether this interpreter is a root interpreter (not spawned from another one)."""
        return self._internal.isRoot()

    def spawn(
        self,
        key: str,
        handle_dialogue: Optional[DialogueHandler] = None,
        handle_choice: Optional[ChoiceHandler] = None,
        handle_finish: Optional[FinishHandler] = None,
    ) -> "Interpreter":
        """Spawn a child interpreter sharing everything with this one except the playhead.

        The child shares the script, state, characters and custom functions, and
        is not started: call ``start()`` on it. Any live child using the same key
        is disposed first, and a restored flow still pending for that key is
        discarded (use ``resume_spawn()`` to continue it instead). Calling
        ``save()`` on any interpreter of the family saves the shared state and
        every playhead.

        Args:
            key: Identifies the child, notably to resume it after a restore.
            handle_dialogue: Dialogue handler of the child (default: the one of this interpreter).
            handle_choice: Choice handler of the child (default: the one of this interpreter).
            handle_finish: Finish handler of the child (default: the one of this interpreter).

        Returns:
            The child Interpreter.
        """
        return _wrapper_for(self._internal.spawn(key, *_child_bridges(handle_dialogue, handle_choice, handle_finish)))

    def resume_spawn(
        self,
        key: str,
        handle_dialogue: Optional[DialogueHandler] = None,
        handle_choice: Optional[ChoiceHandler] = None,
        handle_finish: Optional[FinishHandler] = None,
    ) -> "Interpreter":
        """Rebuild a child interpreter from the flow saved under ``key``.

        Use it after ``restore()`` on the root interpreter (or ``Loreline.resume()``).
        The child is not resumed yet: call ``resume()`` on it.

        Args:
            key: The key the child had when it was saved (see ``resumable_spawn_keys()``).
            handle_dialogue: Dialogue handler of the child (default: the one of this interpreter).
            handle_choice: Choice handler of the child (default: the one of this interpreter).
            handle_finish: Finish handler of the child (default: the one of this interpreter).

        Returns:
            The restored child Interpreter.
        """
        return _wrapper_for(self._internal.resumeSpawn(key, *_child_bridges(handle_dialogue, handle_choice, handle_finish)))

    def resumable_spawn_keys(self) -> List[str]:
        """Keys of the saved children not resumed with ``resume_spawn()`` (nor replaced with ``spawn()``) yet."""
        return list(self._internal.resumableSpawnKeys())

    def seed_random(self, seed: Optional[float] = None) -> None:
        """Reseed the random generator shared by this interpreter, its root and every child.

        The generator is part of save data, so a restored game draws the same random
        values as it would have without the save. Call this after a restore to break
        that on purpose.

        Args:
            seed: The seed of the new sequence. If None, a seed is taken from the clock.
        """
        self._internal.seedRandom(seed)

    def prepare_caches(self) -> None:
        """Build now what the interpreter would otherwise build the first time it needs it.

        The cost is then paid at a chosen moment, like a loading screen, rather than
        during play: for now, what each ``when`` block needs to pick a rule, which takes
        a moment on blocks of thousands of rules. Optional, it never changes what the
        script plays, and a second call only builds what is missing. Interpreters
        spawned from this one share these caches. See also the ``prepare_caches``
        argument of ``play()`` and ``resume()``.
        """
        self._internal.prepareCaches()

    def dispose(self) -> None:
        """Stop a child interpreter for good.

        Its playhead is cleared, it is not part of saves anymore, and callbacks
        it handed out become no-ops. Raises an error on a root interpreter.
        """
        self._internal.dispose()

    def start(self, beat_name: Optional[str] = None) -> None:
        """Start or restart execution from a specific beat.

        Args:
            beat_name: Name of the beat to start from. If None, starts
                       from the first beat.
        """
        self._internal.start(beat_name)

    def get_character(self, name: str) -> Any:
        """Get a character's fields by name.

        Args:
            name: The character identifier.

        Returns:
            The character's fields object, or None if not found.
        """
        return self._internal.getCharacter(name)

    def get_character_field(self, character: str, field: str) -> Any:
        """Get a specific field of a character.

        Args:
            character: The character identifier.
            field: The field name to retrieve.

        Returns:
            The field value, or None if not found.
        """
        return self._internal.getCharacterField(character, field)

    def set_character_field(self, character: str, field: str, value: Any) -> None:
        """Set a specific field of a character.

        Args:
            character: The character identifier.
            field: The field name to set.
            value: The value to assign.
        """
        self._internal.setCharacterField(character, field, value)

    def get_state_field(self, name: str) -> Any:
        """Get a state field by name, resolving from the current scope outward.

        Args:
            name: The field name to retrieve.

        Returns:
            The field value, or None if not found.
        """
        return self._internal.getStateField(name)

    def set_state_field(self, name: str, value: Any) -> None:
        """Set a state field by name, resolving from the current scope outward.

        Args:
            name: The field name to set.
            value: The value to assign.
        """
        self._internal.setStateField(name, value)

    def get_top_level_state_field(self, name: str) -> Any:
        """Get a field from the top-level state directly.

        Args:
            name: The field name to retrieve.

        Returns:
            The field value, or None if not found.
        """
        return self._internal.getTopLevelStateField(name)

    def set_top_level_state_field(self, name: str, value: Any) -> None:
        """Set a field on the top-level state directly.

        Args:
            name: The field name to set.
            value: The value to assign.
        """
        self._internal.setTopLevelStateField(name, value)

    def current_node(self) -> Optional[Node]:
        """Return the current node being executed.

        During a dialogue callback, this returns the dialogue statement node.
        During a choice callback, this returns the choice statement node.

        Returns:
            The current Node, or None if no node is being executed.
        """
        node = self._internal.currentNode()
        return Node(node) if node is not None else None


# -- Loreline (main API) -------------------------------------------------

class Loreline:
    """Main public API for the Loreline interactive fiction runtime.

    All methods are static. Typical usage::

        script = Loreline.parse(source)
        interp = Loreline.play(script, on_dialogue, on_choice, on_finish)
    """

    @staticmethod
    def parse(
        source: str,
        file_path: Optional[str] = None,
        handle_file: Optional[ImportsFileHandler] = None,
        callback: Optional[Callable[[Script], None]] = None,
    ) -> Optional[Script]:
        """Parse a Loreline script string into a Script AST.

        Args:
            source: The ``.lor`` script content.
            file_path: Optional file path for resolving imports.
                       Requires ``handle_file`` to also be provided.
            handle_file: Optional handler to load imported files.
            callback: Optional callback receiving the parsed Script.
                      Useful when ``handle_file`` resolves asynchronously.

        Returns:
            The parsed Script, or None if loaded asynchronously.

        Raises:
            Exception: If the script contains syntax errors.
        """
        wrapped_callback = None
        if callback is not None:
            def wrapped_callback(internal_script):
                callback(Script(internal_script))

        result = _core.loreline_Loreline.parse(
            source, file_path, handle_file, wrapped_callback,
        )
        if result is not None:
            return Script(result)
        return None

    @staticmethod
    def play(
        script: Script,
        handle_dialogue: DialogueHandler,
        handle_choice: ChoiceHandler,
        handle_finish: FinishHandler,
        beat_name: Optional[str] = None,
        functions: Optional[dict] = None,
        strict_access: bool = False,
        translations: Any = None,
        prepare_caches: bool = False,
        dynamic_fields: bool = False,
    ) -> Interpreter:
        """Start playing a parsed script.

        Args:
            script: A parsed Script from ``parse()``.
            handle_dialogue: Called when dialogue text should be displayed.
            handle_choice: Called when the player must make a choice.
            handle_finish: Called when script execution completes.
            beat_name: Optional beat to start from (default: first beat).
            functions: Optional dict of ``{name: callable}`` custom functions.
            strict_access: If True, accessing undefined variables raises an error.
            translations: Optional translations map from ``load_locale()``.
            prepare_caches: If True, the caches of the interpreter are prepared
                before the script starts, like ``Interpreter.prepare_caches()``.
            dynamic_fields: If True, the objects that hold fields may hold names
                the script doesn't declare for them. When False (the default),
                the interpreter takes shortcuts from what the script declares
                to run faster.

        Returns:
            The running Interpreter instance.
        """
        options = _core._hx_AnonObject({
            "functions": _wrap_functions(functions),
            "strictAccess": strict_access,
            "translations": translations,
            "prepareCaches": prepare_caches,
            "dynamicFields": dynamic_fields,
        })

        internal = _core.loreline_Loreline.play(
            script._internal,
            _make_dialogue_bridge(handle_dialogue),
            _make_choice_bridge(handle_choice),
            _make_finish_bridge(handle_finish),
            beat_name,
            options,
        )
        return _wrapper_for(internal)

    @staticmethod
    def resume(
        script: Script,
        handle_dialogue: DialogueHandler,
        handle_choice: ChoiceHandler,
        handle_finish: FinishHandler,
        save_data: Any,
        beat_name: Optional[str] = None,
        functions: Optional[dict] = None,
        strict_access: bool = False,
        translations: Any = None,
        prepare_caches: bool = False,
        dynamic_fields: bool = False,
    ) -> Interpreter:
        """Resume a script from saved state.

        Args:
            script: A parsed Script from ``parse()``.
            handle_dialogue: Called when dialogue text should be displayed.
            handle_choice: Called when the player must make a choice.
            handle_finish: Called when script execution completes.
            save_data: The opaque save-data object from ``Interpreter.save()``.
            beat_name: Optional beat name to override resume point.
            functions: Optional dict of custom functions.
            strict_access: If True, accessing undefined variables raises an error.
            translations: Optional translations map from ``load_locale()``.
            prepare_caches: If True, the caches of the interpreter are prepared
                before the script starts, like ``Interpreter.prepare_caches()``.
            dynamic_fields: If True, the objects that hold fields may hold names
                the script doesn't declare for them. When False (the default),
                the interpreter takes shortcuts from what the script declares
                to run faster.

        Returns:
            The running Interpreter instance.
        """
        options = _core._hx_AnonObject({
            "functions": _wrap_functions(functions),
            "strictAccess": strict_access,
            "translations": translations,
            "prepareCaches": prepare_caches,
            "dynamicFields": dynamic_fields,
        })

        internal = _core.loreline_Loreline.resume(
            script._internal,
            _make_dialogue_bridge(handle_dialogue),
            _make_choice_bridge(handle_choice),
            _make_finish_bridge(handle_finish),
            save_data,
            beat_name,
            options,
        )
        return _wrapper_for(internal)

    @staticmethod
    def extract_translations(script: Script) -> Any:
        """Extract the translations of a parsed translation file, by their ``#id``.

        To play a story in a language, use ``load_locale()`` instead: the
        interpreter looks translations up by file, which this map doesn't hold.

        Args:
            script: A parsed translation script (``.XX.lor`` file).

        Returns:
            The translations of the file, by ``#id``.
        """
        return _core.loreline_Loreline.extractTranslations(script._internal)

    @staticmethod
    def translation_format(name: str, enabled: bool) -> None:
        """Enable or disable runtime support for an alternative translation file format.

        By default only ``.<locale>.lor`` files are tried by ``load_locale``. Call
        this to opt in to additional formats. Known names: ``"po"`` (.po),
        ``"xliff"`` (.xliff, .xlf), ``"csv"`` (.csv, .tsv). Unknown names are
        accepted silently for forward compatibility.
        """
        _core.loreline_Loreline.translationFormat(name, enabled)

    @staticmethod
    def last_error() -> Optional[Any]:
        """Return the error from the most recent failed ``parse()`` or
        ``load_locale()`` call, or ``None`` on success.

        In async mode (callback supplied) the callback fires with ``None`` on
        failure and this method tells you what went wrong. In sync mode the
        call throws, and this method returns the same error, so it can be
        inspected after the except block.

        Not thread-safe: read immediately after the call returns.
        """
        return _core.loreline_Loreline.lastError()

    @staticmethod
    def load_locale(
        locale: str,
        script: Script,
        file_path: Optional[str] = None,
        handle_file: Optional[ImportsFileHandler] = None,
        callback: Optional[Callable[[Any], None]] = None,
    ) -> Any:
        """Load translations for a specific locale, walking the script's full import tree.

        For each file involved in the script (root + transitively imported), looks up
        the corresponding translation file by inserting ``.<locale>`` before the
        extension (e.g. ``characters.lor`` -> ``characters.fr.lor``). Missing
        translation files are silently skipped.

        Args:
            locale: The locale code (e.g. ``"fr"``).
            script: The parsed source script (must have been parsed with a file
                    path, or ``file_path`` must be provided).
            file_path: Optional override for where to look for translation files.
                       Defaults to the script's own file path.
            handle_file: File handler used to read translation files.
            callback: Called with the merged translations map. Required when
                      ``handle_file`` is asynchronous.

        Returns:
            The merged translations map (synchronously, when ``handle_file`` is sync).
        """
        return _core.loreline_Loreline.loadLocale(
            locale, script._internal, file_path, handle_file, callback,
        )

    @staticmethod
    def print(script: Script, indent: str = "  ", newline: str = "\n") -> str:
        """Print a parsed script back into Loreline source code.

        Args:
            script: A parsed Script from ``parse()``.
            indent: The indentation string (default: two spaces).
            newline: The newline string (default: ``"\\n"``).

        Returns:
            The printed source code.
        """
        return _core.loreline_Loreline.print(script._internal, indent, newline)

    @staticmethod
    def update(delta: float) -> None:
        """Tick pending wait() timers. Call from your game loop every frame.

        The first call enables non-blocking deferred mode for wait();
        before this is called, wait() falls back to blocking sleep (correct for CLI tools).

        Args:
            delta: Time elapsed since last frame in seconds.
        """
        _core.loreline_Timer.update(delta)
