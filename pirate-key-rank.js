var km = require("kolmafia");

var KEY_IDS = [11386, 11387, 11388, 11389];
var REWARD_IDS = [
  11452, 11456, 11448, 11432, 11458, 11445, 11406,
  11404, 11442, 11420, 11419, 11434, 11429, 11449,
  11454, 11446, 11421, 11415, 11437, 11453, 11417,
  11457, 11455, 11439, 11447, 11451, 11450, 11431
];

function fetchQuotes(ids) {
  var url = "https://pricegun.loathers.net/api/" + ids.concat([1]).join(",");
  var response = JSON.parse(km.visitUrl(url, false));
  var records = Array.isArray(response) ? response : [response];
  var quotes = {};

  for (var i = 0; i < records.length; i++) {
    var record = records[i];
    if (!record) continue;

    var id = Number(record.itemId);
    if (ids.indexOf(id) === -1) continue;

    var value = record.value;
    if (value && typeof value.__decimal__ === "string") {
      value = Number(value.__decimal__);
    }
    if (typeof value !== "number" || !isFinite(value) || value <= 0) continue;

    quotes[id] = {
      value: value,
      volume: record.volume,
      timestamp: Number(record.dateTime)
    };
  }
  return quotes;
}

function meat(value) {
  if (value == null) return "-";
  return String(Math.round(value)).replace(/\B(?=(\d{3})+(?!\d))/g, ",");
}

function escapeHtml(value) {
  return String(value).replace(/&/g, "&amp;")
    .replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function tableRow(values, tag) {
  var html = "<tr>";
  for (var i = 0; i < values.length; i++) {
    html += "<" + tag + ">" + escapeHtml(values[i]) + "</" + tag + ">";
  }
  return html + "</tr>";
}

function printTable(headers, rows) {
  var html = '<table border="1" cellpadding="4">' + tableRow(headers, "th");
  for (var i = 0; i < rows.length; i++) {
    html += tableRow(rows[i], "td");
  }
  km.printHtml(html + "</table>");
}

function quoteCells(quote) {
  if (!quote) return ["-", "-", "-"];
  var age = quote.timestamp > 0
    ? Math.max(0, (Date.now() / 1000 - quote.timestamp) / 86400).toFixed(1) + "d"
    : "-";
  return [meat(quote.value), quote.volume == null ? "-" : quote.volume, age];
}

function main() {
  var ids = KEY_IDS.slice();
  var rewards = [];
  var i;

  for (i = 0; i < REWARD_IDS.length; i++) {
    var id = REWARD_IDS[i];
    var item = km.toItem(id);
    rewards.push({ id: id, name: String(item), tradeable: item.tradeable });
    if (item.tradeable) ids.push(id);
  }

  var quotes;
  try {
    quotes = fetchQuotes(ids);
  } catch (error) {
    km.print("Pricegun request failed: " + error, "red");
    return;
  }

  var keyRows = [];
  var keyCost = 0;
  var missingKey = false;
  for (i = 0; i < KEY_IDS.length; i++) {
    var keyId = KEY_IDS[i];
    var keyQuote = quotes[keyId];
    keyRows.push([String(km.toItem(keyId))].concat(quoteCells(keyQuote)));
    if (keyQuote) {
      keyCost += keyQuote.value;
    } else {
      missingKey = true;
    }
  }

  km.print(missingKey
    ? "Key set cost unavailable: at least one key is missing a Pricegun quote."
    : "Estimated key set cost: " + meat(keyCost) + " Meat");
  printTable(["Key", "Pricegun Meat", "Volume", "Quote age"], keyRows);

  rewards.sort(function (a, b) {
    var aValue = quotes[a.id] ? quotes[a.id].value : -1;
    var bValue = quotes[b.id] ? quotes[b.id].value : -1;
    return bValue - aValue || a.name.localeCompare(b.name);
  });

  var rewardRows = [];
  for (i = 0; i < rewards.length; i++) {
    var reward = rewards[i];
    var quote = quotes[reward.id];
    var profit = quote && !missingKey ? quote.value - keyCost : null;
    var margin = profit == null ? "-" : (100 * profit / quote.value).toFixed(1) + "%";
    var label = reward.name + (reward.tradeable ? "" : " (untradeable)");
    rewardRows.push([label].concat(quoteCells(quote), [meat(profit), margin]));
  }

  printTable(
    ["Reward", "Pricegun Meat", "Volume", "Quote age", "Profit (Meat)", "Margin"],
    rewardRows
  );
}

exports.main = main;