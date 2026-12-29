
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


// mallcheck.js shares its once-per-day session cache with garbo and CONSUME.
boolean prepare_store_prices(boolean use_pricegun) {
    if (use_pricegun) return true;
    if (cli_execute("mallcheck.js")) return true;
    print("Could not run mallcheck.js. Install it with git checkout loathers/mall-check.", "red");
    return false;
}

int store_quantity_cap() {
    string setting = get_property("storeCheckerMaxQty");
    return setting == "" ? 10 : to_int(setting);
}

void check_player_store(int target_player_id, boolean buy_items, int price_gap_limit, int max_item_price, int max_budget, float min_discount_pct, boolean use_pricegun, boolean debug_skips, int max_qty) {
    if (max_qty < 1) { print("maxqty must be a positive integer.", "red"); return; }
    string url = "mallstore.php?whichstore=" + target_player_id;
    string page_html = visit_url(url);

    // Identify listings independently of the formatting of their stock and limit.
    string regex_pattern = "(?is)radio\\s+value=['\"]?(\\d+)\\.(\\d+)\\b(.*?)(?=</tr>|radio\\s+value=|$)";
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
            // Reject unaffordable listings before any individual mall lookup.
            if (max_item_price > 0 && store_price > max_item_price) {
                if (debug_skips) print("Skipped " + it + ": listing " + store_price + " exceeds maxprice " + max_item_price + ".");
                continue;
            }

            if (store_price <= 0) {
                if (debug_skips) print("Skipped " + it + ": invalid listing price " + store_price + ".");
                continue;
            }
            string row = group(store_items, 3);
            matcher stock_match = create_matcher("(?i)</b>\\s*\\(([\\d,]+)\\)", row);
            // ASH to_int accepts commas directly in the captured string.
            int stock = 1;
            if (find(stock_match)) {
                stock = to_int(group(stock_match, 1));
            } else if (debug_skips) {
                print("Unknown stock for " + it + ". Limiting to one.");
            }
            matcher limit_match = create_matcher("(?i)Limit\\s+([\\d,]+)\\s*/", row);
            boolean has_limit = find(limit_match);
            int store_limit = has_limit ? to_int(group(limit_match, 1)) : max_qty;
            int quantity = min(max_qty, stock);
            if (has_limit) quantity = min(quantity, store_limit);
            if (debug_skips) {
                print(it + " | Stock: " + stock + " | Store limit: " + (has_limit ? to_string(store_limit) : "none shown") + " | Cap: " + max_qty + " | Quantity before budget: " + quantity);
            }
            if (quantity < 1) {
                if (debug_skips) print("Skipped " + it + ": stock or store limit is zero.");
                continue;
            }
            if (max_budget > 0) quantity = min(quantity, (max_budget - total_spent) / store_price);
            if (quantity < 1) {
                if (debug_skips) print("Skipped " + it + ": price " + store_price + " exceeds remaining budget " + (max_budget - total_spent) + ".");
                continue;
            }
            if (buy_items) {
                quantity = min(quantity, my_meat() / store_price);
                if (quantity < 1) {
                    if (debug_skips) print("Skipped " + it + ": price " + store_price + " exceeds Meat on hand " + my_meat() + ".");
                    continue;
                }
            }

            int reference_price = use_pricegun ? quotes[item_id] : mall_price(it);

            if (debug_skips && reference_price <= 0) print("Skipped " + it + ": no usable " + source + " quote.");
            if (reference_price > 0) {
                int price_gap = reference_price - store_price;
                float discount_pct = 100.0 * price_gap / reference_price;

                if (debug_skips && (price_gap <= price_gap_limit || discount_pct < min_discount_pct))
                    print("Skipped " + it + (price_gap <= price_gap_limit ? ": gap too small" : ": discount too low") + ", listing " + store_price + ", " + source + " " + reference_price + ", gap " + price_gap + ", discount " + to_string(discount_pct, "%.1f") + "%.");
                if (price_gap > price_gap_limit && discount_pct >= min_discount_pct) {
                    print("");
                    
                    print("Item: " + it, "green");
                    print("  Store Price: " + format_with_commas(store_price));
                    print("  " + source + ": " + format_with_commas(reference_price));
                    print("  Difference:  " + format_with_commas(price_gap) + " Meat", "blue");
                    print("  Discount:    " + to_string(discount_pct, "%.1f") + "%");

                    print("  Quantity:    " + quantity);
                    if (buy_items) {
                        string buy_url = "mallstore.php?whichstore=" + target_player_id + "&buying=Yep.&whichitem=" + item_id + "." + store_price + "&pwd=" + my_hash() + "&quantity=";
                        int filled = 0;
                        int batch = quantity;
                        while (filled < quantity) {
                            int before = item_amount(it);
                            string response = visit_url(buy_url + batch, true);
                            int received = item_amount(it) - before;
                            cli_execute("wait 1");
                            if (received > 0) {
                                filled += received;
                                if (received < batch) break;
                            } else if (batch > 1 && (contains_text(response, "may only buy") || contains_text(response, "can only buy"))) {
                                // The posted limit can exceed today's remaining allowance.
                                batch = 1;
                            } else {
                                if (debug_skips) print("Skipped remaining " + it + ": no purchase confirmed.", "gray");
                                break;
                            }
                        }
                        quantity = filled;
                        print("  Bought:      " + quantity);
                    }
                    total_spent += quantity * store_price;
                    meat_saved += quantity * price_gap;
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

void check_player_store(int target_player_id, boolean buy_items, int price_gap_limit, int max_item_price, int max_budget, float min_discount_pct, boolean use_pricegun, boolean debug_skips) {
    check_player_store(target_player_id, buy_items, price_gap_limit, max_item_price, max_budget, min_discount_pct, use_pricegun, debug_skips, store_quantity_cap());
}

// Single main function to parse named arguments from the gCLI
void check_player_store(int target_player_id, boolean buy_items, int price_gap_limit, int max_item_price, int max_budget, float min_discount_pct, boolean use_pricegun) {
    check_player_store(target_player_id, buy_items, price_gap_limit, max_item_price, max_budget, min_discount_pct, use_pricegun, false);
}

void check_player_store(int target_player_id, boolean buy_items, int price_gap_limit, int max_item_price, int max_budget, float min_discount_pct) {
    check_player_store(target_player_id, buy_items, price_gap_limit, max_item_price, max_budget, min_discount_pct, false);
}

void main(string args) {
    int max_qty = store_quantity_cap();
    boolean debug_skips = false;
    boolean use_pricegun = false;
    int target_player_id = 0;
    
    // 1. Set hardcoded fallbacks
    boolean buy_items = false;
    int price_gap_limit = 1000;
    int max_item_price = 10000; 
    int max_budget = 100000;
    float min_discount_pct = 50.0;
    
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
            
            if (key == "maxqty") max_qty = to_int(val);
            else if (key == "buy") buy_items = to_boolean(val);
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
        print("Usage: store_checker 123456 [buy=true/false] [pricegun] [debug] [gap=1000] [maxprice=X] [budget=Y] [maxqty=10]", "gray");
        return;
    }
    
    if (max_qty < 1) { print("maxqty must be a positive integer.", "red"); return; }
    if (!prepare_store_prices(use_pricegun)) return;
    check_player_store(target_player_id, buy_items, price_gap_limit, max_item_price, max_budget, min_discount_pct, use_pricegun, debug_skips, max_qty);
}
