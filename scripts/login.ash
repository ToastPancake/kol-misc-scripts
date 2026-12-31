void main() {
    cli_execute("ptrack breakfast");
    cli_execute("call daily-store-check.ash");
    if (get_property("onlyFaxCleanupEnabled") == "true") {
        cli_execute("call onlyfax-cleanup.js login");
    }
}