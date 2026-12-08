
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


void check_player_store(int target_player_id, boolean buy_items, int price_gap_limit, int max_item_price, int max_budget) {
    string url = "mallstore.php?whichstore=" + target_player_id;
    string page_html = visit_url(url);

    string regex_pattern = "<b>(.*?)</b>.*?([0-9,]+)\\s*Meat";
    matcher store_items = create_matcher(regex_pattern, page_html);

    if (buy_items) {
        print("Scanning and PURCHASING items from Player ID: " + target_player_id);
    } else {
        print("Scanning store for Player ID: " + target_player_id);
    }
    
    print("--------------------------------------------------", "blue");
    print("Settings | Gap: >" + price_gap_limit + " | Max Price: " + (max_item_price > 0 ? to_string(max_item_price) : "None") + " | Budget: " + (max_budget > 0 ? to_string(max_budget) : "None"), "gray");   
    print("--------------------------------------------------", "blue");

    int items_checked = 0;
    int meat_saved = 0;
    int total_spent = 0;

    while (find(store_items)) {
        string item_name = group(store_items, 1);
        string price_string = group(store_items, 2);

        price_string = replace_string(price_string, ",", "");
        int store_price = to_int(price_string);
        
        item it = to_item(item_name);

        if (it != $item[none]) {
            int hist_price = historical_price(it);

            if (hist_price > 0) {
                int price_gap = hist_price - store_price;

                if (price_gap > price_gap_limit) {
                    
                    // SAFETY 1: Enforce the maximum allowed price per item
                    if (max_item_price > 0 && store_price > max_item_price) {
                        continue; 
                    }

                    // SAFETY 2: Enforce the total spending budget
                    if (buy_items && max_budget > 0 && (total_spent + store_price > max_budget)) {
                        print("Total budget limit (" + format_with_commas(max_budget) + ") reached! Stopping purchases.", "red");
                        break; 
                    }

                    float age = historical_age(it);

                    print("");
                    
                    print("Item: " + it, "green");
                    print("  Store Price: " + format_with_commas(store_price));
                    print("  Hist Price:  " + format_with_commas(hist_price) + " (Data is " + to_string(age, "%.3f") + " days old)");
                    print("  Difference:  " + format_with_commas(price_gap) + " Meat", "blue");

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
                            print("  Skipped: Hit daily purchase limit for this item.", "orange");
                            continue; // Skip the meat math below and move to the next item
                        } else if (contains_text(response, "doesn't have that many") || contains_text(response, "doesn't have that item")) {
                            print("  Skipped: Item already sold out.", "orange");
                            continue; 
                        }
                    }

                    total_spent += store_price;
                    meat_saved += price_gap;
                }
            }
            items_checked += 1;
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
void main(string args) {
    int target_player_id = 0;
    
    // 1. Set hardcoded fallbacks
    boolean buy_items = false;
    int price_gap_limit = 1000;
    int max_item_price = 0; 
    int max_budget = 10000;
    
    // 2. Override with your KoLmafia global preferences (if you have set them)
    if (get_property("storeCheckerBuy") != "") buy_items = to_boolean(get_property("storeCheckerBuy"));
    if (get_property("storeCheckerGap") != "") price_gap_limit = to_int(get_property("storeCheckerGap"));
    if (get_property("storeCheckerMaxPrice") != "") max_item_price = to_int(get_property("storeCheckerMaxPrice"));
    if (get_property("storeCheckerBudget") != "") max_budget = to_int(get_property("storeCheckerBudget"));
    
    // 3. Override with any flags provided directly in the gCLI command
    string[] tokens = split_string(args, "\\s+");
    foreach i, token in tokens {
        if (contains_text(token, "=")) {
            string[] parts = split_string(token, "=");
            string key = to_lower_case(parts[0]);
            string val = parts[1];
            
            if (key == "buy") buy_items = to_boolean(val);
            else if (key == "gap") price_gap_limit = to_int(val);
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
        print("Usage: store_checker 123456 [buy=true/false] [gap=1000] [maxprice=X] [budget=Y]", "gray");
        return;
    }
    
    check_player_store(target_player_id, buy_items, price_gap_limit, max_item_price, max_budget);
}