package loreline;

enum abstract Quotes(Int) {

    var Unquoted = 0;

    var DoubleQuotes = 1;

    /**
     * Backticks delimit a string without being part of it, even in displayed
     * text, where double quotes show
     */
    var Backticks = 2;

    public function toString() {
        return switch abstract {
            case Unquoted: "Unquoted";
            case DoubleQuotes: "DoubleQuotes";
            case Backticks: "Backticks";
        }
    }

}
