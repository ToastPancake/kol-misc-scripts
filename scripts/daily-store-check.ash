import <store-checker.ash>;

void main(string ... flags) {
    int max_qty = store_quantity_cap();
    boolean force_scan = false;
    boolean debug_skips = false;
    boolean use_pricegun = false;
    foreach i, flag in split_string(join_strings(flags, " "), "\\s+") {
        if (starts_with(to_lower_case(flag), "maxqty=")) {
            max_qty = to_int(substring(flag, 7));
            continue;
        }
        if (flag == "") continue;
        if (to_lower_case(flag) == "debug") { debug_skips = true; continue; }
        if (to_lower_case(flag) == "pricegun") { use_pricegun = true; continue; }
        if (to_lower_case(flag) != "override") {
            print("Usage: daily-store-check [override] [pricegun] [debug] [maxqty=10]", "red");
            return;
        }
        force_scan = true;
    }
    if (max_qty < 1) { print("maxqty must be a positive integer.", "red"); return; }
    int[int] player_ids = { 3798921, 545961, 2341947, 627533, 1472686, 3165719, 397245, 1491053, 2740318, 2050144, 1076753 };

    boolean buy_items = true;
    int price_gap_limit = 1000;
    int max_item_price = 1000; 
    int budget_per_store = 20000;
    float min_discount_pct = 50.0;

    string run_property = "dailyStoreCheckLastRun";
    string today = today_to_string();

    if (!force_scan && get_property(run_property) == today) {
        print("Daily store check already attempted for " + today + ".");
        return;
    }

    if (!prepare_store_prices(use_pricegun)) return;

    // Record the attempt before buying so a reconnect won't repeat a partial run.
    set_property(run_property, today);

    foreach index, player_id in player_ids {
        check_player_store(
            player_id,
            buy_items,
            price_gap_limit,
            max_item_price,
            budget_per_store,
            min_discount_pct,
            use_pricegun,
            debug_skips,
            max_qty
        );
    }
}
