
// Helper function to format an integer into a string with commas
string format_with_commas(int n) {
    string str = to_string(n);
    if (length(str) <= 3) return str;
    
    string result = "";
    int count = 0;
    for (int i = length(str) - 1; i >= 0; i--) {
        result = char_at(str, i) + result;
        count++;
        if (count == 3 && i != 0) {
            result = "," + result;
            count = 0;
        }
    }
    return result;
}

int[int] store_pricegun_quotes(string page_html, string listing_pattern) {
    matcher listings = create_matcher(listing_pattern, page_html);
    boolean[int] seen;
    string ids = "";

    while (find(listings)) {
        int id = to_int(group(listings, 1));
        if (seen[id]) continue;
        seen[id] = true;
        if (ids != "") ids += ",";
        ids += to_string(id);
    }

    int[int] quotes;
    if (ids == "") return quotes;

    string quote_file = "store-checker-pricegun-quotes.txt";
    buffer empty_buffer;
    if (!buffer_to_file(empty_buffer, quote_file)) {
        print("Could not clear the Pricegun quote file.", "red");
        return quotes;
    }

    if (!cli_execute("call store-checker-pricegun.js " + ids)) {
        print("Pricegun helper failed.", "red");
        return quotes;
    }

    string output = to_string(file_to_buffer(quote_file));

    matcher matches = create_matcher("PGQUOTE ([0-9]+) ([0-9]+)", output);
    while (find(matches)) {
        quotes[to_int(group(matches, 1))] = to_int(group(matches, 2));
    }

    print("Pricegun priced " + count(quotes) + " of " + count(seen) + " distinct listings.");
    return quotes;
}


void check_player_store(int target_player_id, boolean buy_items, int price_gap_limit, int max_item_price, int max_budget, float min_discount_pct, boolean use_pricegun, boolean debug_skips) {
    string url = "mallstore.php?whichstore=" + target_player_id;
    string page_html = visit_url(url);

    string regex_pattern = "radio\\s+value=(\\d+)\\.(\\d+)\\b";
    matcher store_items = create_matcher(regex_pattern, page_html);
    string source = use_pricegun ? "Pricegun" : "Mall";
    print("Reference price: " + source);
    int[int] quotes;
    if (use_pricegun) quotes = store_pricegun_quotes(page_html, regex_pattern);

    if (!find(create_matcher(regex_pattern, page_html))) { print("No store listings parsed for " + target_player_id + ".", "red"); return; }
    if (use_pricegun && count(quotes) == 0 && buy_items) {
        print("No priced listings for store " + target_player_id + ".", "red");
        return;
    }

    if (buy_items) {
        print("Scanning and PURCHASING items from Player ID: " + target_player_id);
    } else {
        print("Scanning store for Player ID: " + target_player_id);
    }
    
    print("--------------------------------------------------", "blue");
    print("Settings | Gap: >" + price_gap_limit + " | Max Price: " + (max_item_price > 0 ? to_string(max_item_price) : "None") + " | Budget: " + (max_budget > 0 ? to_string(max_budget) : "None"), "gray");   
    print("--------------------------------------------------", "blue");

    print("Minimum discount: " + min_discount_pct + "%");
    int items_checked = 0;
    int meat_saved = 0;
    int total_spent = 0;

    while (find(store_items)) {
        int item_id = to_int(group(store_items, 1));
        item it = to_item(item_id);
        int store_price = to_int(group(store_items, 2));

        if (it != $item[none]) {
            items_checked += 1;
            int reference_price = use_pricegun ? quotes[item_id] : mall_price(it);

            if (debug_skips && reference_price <= 0) print("Skipped " + it + ": no usable " + source + " quote.");
            if (reference_price > 0) {
                int price_gap = reference_price - store_price;
                float discount_pct = 100.0 * price_gap / reference_price;

                if (debug_skips && (price_gap <= price_gap_limit || discount_pct < min_discount_pct))
                    print("Skipped " + it + ": listing " + store_price + ", " + source + " " + reference_price + ", gap " + price_gap + ", discount " + to_string(discount_pct, "%.1f") + "%.");
                if (price_gap > price_gap_limit && discount_pct >= min_discount_pct) {
                    
                    // SAFETY 1: Enforce the maximum allowed price per item
                    if (max_item_price > 0 && store_price > max_item_price) {
                        if (debug_skips) print("Skipped " + it + ": listing " + store_price + " exceeds maxprice " + max_item_price + ".");
                        continue;
                    }

                    // SAFETY 2: Enforce the total spending budget
                    if (buy_items && max_budget > 0 && (store_price > max_budget - total_spent)) {
                        if (debug_skips) print("Skipping " + it + ": exceeds remaining store budget.", "gray");
                        continue; 
                    }

                    print("");
                    
                    print("Item: " + it, "green");
                    print("  Store Price: " + format_with_commas(store_price));
                    print("  " + source + ": " + format_with_commas(reference_price));
                    print("  Difference:  " + format_with_commas(price_gap) + " Meat", "blue");
                    print("  Discount:    " + to_string(discount_pct, "%.1f") + "%");

                    if (buy_items) {
                        print("Purchasing 1 " + it + " for " + format_with_commas(store_price) + " Meat...", "red");
                        
                        // Use the exact ItemID.Price format from your browser trace
                        string whichitem_val = to_int(it) + "." + store_price;

                        // Construct the exact POST payload your browser sent
                        string buy_url = "mallstore.php?whichstore=" + target_player_id + "&buying=Yep.&whichitem=" + whichitem_val + "&quantity=1&pwd=" + my_hash();
                        
                        // visit_url with 'true' sends this as a POST request
                        string response = visit_url(buy_url, true);
                        
                        cli_execute("wait 1"); 
                        
                        // Check the returned HTML for failure messages
                        if (contains_text(response, "You may only buy") || contains_text(response, "You can only buy")) {
                            if (debug_skips) print("  Skipped: Hit daily purchase limit for this item.", "orange");
                            continue; // Skip the meat math below and move to the next item
                        } else if (contains_text(response, "doesn't have that many") || contains_text(response, "doesn't have that item")) {
                            if (debug_skips) print("  Skipped: Item already sold out.", "orange");
                            continue; 
                        }
                    }

                    total_spent += store_price;
                    meat_saved += price_gap;
                }
            }
        }
    }
    
    print("--------------------------------------------------", "blue");
    print("Scan complete. Processed " + format_with_commas(items_checked) + " items.");
    
    if (buy_items) {
        print("You spent " + format_with_commas(total_spent) + " meat.", "gray");
        print("You saved " + format_with_commas(meat_saved) + " meat.", "red");
    } else {
        
        print("You would spend " + format_with_commas(total_spent) + " meat if you bought these items.", "gray");
        print("You would save " + format_with_commas(meat_saved) + " meat if you bought these items.", "red");
    }
}

// Single main function to parse named arguments from the gCLI
void check_player_store(int target_player_id, boolean buy_items, int price_gap_limit, int max_item_price, int max_budget, float min_discount_pct, boolean use_pricegun) {
    check_player_store(target_player_id, buy_items, price_gap_limit, max_item_price, max_budget, min_discount_pct, use_pricegun, false);
}

void check_player_store(int target_player_id, boolean buy_items, int price_gap_limit, int max_item_price, int max_budget, float min_discount_pct) {
    check_player_store(target_player_id, buy_items, price_gap_limit, max_item_price, max_budget, min_discount_pct, false);
}

void main(string args) {
    boolean debug_skips = false;
    boolean use_pricegun = false;
    int target_player_id = 0;
    
    // 1. Set hardcoded fallbacks
    boolean buy_items = false;
    int price_gap_limit = 1000;
    int max_item_price = 10000; 
    int max_budget = 100000;
    float min_discount_pct = 0.50;
    
    // 2. Override with your KoLmafia global preferences (if you have set them)
    if (get_property("storeCheckerBuy") != "") buy_items = to_boolean(get_property("storeCheckerBuy"));
    if (get_property("storeCheckerGap") != "") price_gap_limit = to_int(get_property("storeCheckerGap"));
    if (get_property("storeCheckerMaxPrice") != "") max_item_price = to_int(get_property("storeCheckerMaxPrice"));
    if (get_property("storeCheckerBudget") != "") max_budget = to_int(get_property("storeCheckerBudget"));
    if (get_property("storeCheckerDiscount") != "") min_discount_pct = to_float(get_property("storeCheckerDiscount"));
    
    // 3. Override with any flags provided directly in the gCLI command
    string[] tokens = split_string(args, "\\s+");
    foreach i, token in tokens {
        if (to_lower_case(token) == "debug") { debug_skips = true; continue; }
        if (to_lower_case(token) == "pricegun") { use_pricegun = true; continue; }
        if (to_lower_case(token) == "buy") {
            buy_items = true;
            continue;
        }

        if (contains_text(token, "=")) {
            string[] parts = split_string(token, "=");
            string key = to_lower_case(parts[0]);
            string val = parts[1];
            
            if (key == "buy") buy_items = to_boolean(val);
            else if (key == "gap") price_gap_limit = to_int(val);
            else if (key == "discount") min_discount_pct = to_float(val);
            else if (key == "maxprice") max_item_price = to_int(val);
            else if (key == "budget") max_budget = to_int(val);
            else if (key == "id" || key == "player") target_player_id = to_int(val);
        } else {
            if (to_int(token) > 0 && target_player_id == 0) {
                target_player_id = to_int(token);
            }
        }
    }
    
    if (target_player_id == 0) {
        print("Error: No player ID provided.", "red");
        print("Usage: store_checker 123456 [buy=true/false] [pricegun] [debug] [gap=1000] [maxprice=X] [budget=Y]", "gray");
        return;
    }
    
    check_player_store(target_player_id, buy_items, price_gap_limit, max_item_price, max_budget, min_discount_pct, use_pricegun, debug_skips);
}