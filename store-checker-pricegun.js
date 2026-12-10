var km = require("kolmafia");

var CACHE_FILE = "store-checker-pricegun-sales-cache.json";
var QUOTE_FILE = "store-checker-pricegun-quotes.txt";
var QUOTE_TTL = 24 * 60 * 60 * 1000;
var MISSING_TTL = 60 * 60 * 1000;

function readCache() {
  try {
    var raw = String(km.fileToBuffer(CACHE_FILE));
    var parsed = raw ? JSON.parse(raw) : {};
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
      return parsed;
    }
  } catch (error) {
    // An unreadable cache can be rebuilt from Pricegun.
  }
  return {};
}

function isFresh(entry, now) {
  if (!entry || typeof entry.fetchedAt !== "number") return false;
  if (entry.value !== null &&
      (typeof entry.value !== "number" || !isFinite(entry.value) || entry.value <= 0)) {
    return false;
  }

  var age = now - entry.fetchedAt;
  return age >= 0 && age < (entry.value === null ? MISSING_TTL : QUOTE_TTL);
}

function pricegunNumber(raw) {
  if (raw && typeof raw.__decimal__ === "string") {
    raw = raw.__decimal__;
  }
  if (typeof raw !== "number" && typeof raw !== "string") return NaN;
  return Number(raw);
}

function pricegunValue(record) {
  if (!Array.isArray(record.sales)) return NaN;

  var sales = [];
  var totalUnits = 0;

  record.sales.forEach(function (sale) {
    var price = pricegunNumber(sale.unitPrice);
    var units = pricegunNumber(sale.quantity);
    if (!isFinite(price) || price <= 0 || !isFinite(units) || units <= 0) {
      return;
    }
    sales.push({ price: price, units: units });
    totalUnits += units;
  });

  sales.sort(function (a, b) {
    return a.price - b.price;
  });

  var unitsSeen = 0;
  for (var i = 0; i < sales.length; i++) {
    unitsSeen += sales[i].units;
    if (unitsSeen >= totalUnits / 2) return sales[i].price;
  }

  return NaN;
}

function fetchBatch(batch, cache) {
  var requested = batch.indexOf("1") === -1 ? batch.concat(["1"]) : batch;
  var url = "https://pricegun.loathers.net/api/" + requested.join(",");
  var response = JSON.parse(km.visitUrl(url, false));
  var records = Array.isArray(response) ? response : [response];

  // The extra item gives us a way to distinguish a valid batch from an error payload.
  var hasItemRecord = records.some(function (record) {
    return record && requested.indexOf(String(record.itemId)) !== -1;
  });
  if (!hasItemRecord) throw new Error("Pricegun returned no recognizable item records.");

  var values = {};
  records.forEach(function (record) {
    if (!record || batch.indexOf(String(record.itemId)) === -1) return;

    var value = pricegunValue(record);
    if (typeof value === "number" && isFinite(value) && value > 0) {
      values[record.itemId] = value;
    }
  });

  var fetchedAt = Date.now();
  batch.forEach(function (id) {
    cache[id] = {
      value: values[id] === undefined ? null : values[id],
      fetchedAt: fetchedAt
    };
  });
}

function main(args) {
  var seen = {};
  var ids = String(args || "").split(",").filter(function (id) {
    if (!/^[1-9][0-9]*$/.test(id) || seen[id]) return false;
    seen[id] = true;
    return true;
  });

  var cache = readCache();
  var now = Date.now();
  var pending = ids.filter(function (id) {
    return !isFresh(cache[id], now);
  });

  var changed = false;
  for (var start = 0; start < pending.length; start += 99) {
    try {
      fetchBatch(pending.slice(start, start + 99), cache);
      changed = true;
    } catch (error) {
      km.print("Pricegun lookup failed: " + error, "red");
      break;
    }
  }

  var lines = [];
  now = Date.now();
  ids.forEach(function (id) {
    var entry = cache[id];
    if (isFresh(entry, now) && entry.value !== null) {
      lines.push("PGQUOTE " + id + " " + Math.round(entry.value));
    }
  });

  if (!km.bufferToFile(lines.join("\n"), QUOTE_FILE)) {
    throw new Error("Could not write the Pricegun quote file.");
  }
  if (changed && !km.bufferToFile(JSON.stringify(cache), CACHE_FILE)) {
    km.print("Could not save the Pricegun cache for future runs.", "red");
  }
}

exports.main = main;