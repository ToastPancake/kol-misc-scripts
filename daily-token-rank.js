/* Rank Vending Machine rewards by estimated net Meat per Fat Loot Token. */
var km = require('kolmafia');

var SHOP = [
  ["Boris's key", 1],
  ["Jarlsberg's key", 1],
  ["Sneaky Pete's key", 1],
  ["Boris's ring", 1],
  ["Jarlsberg's earring", 1],
  ["Sneaky Pete's breath spray", 1],
  ["potato sprout", 1],
  ["dried gelatinous cube", 27],
  ["Spellbook: Walberg's Dim Bulb", 15],
  ["Spellbook: Singer's Faithful Ocelot", 15],
  ["Spellbook: Drescher's Annoying Noise", 15],
  ["sewing kit", 1]
];

function escapeHtml(value) {
  return String(value).replace(/&/g, '&amp;').replace(/</g, '&lt;')
    .replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}

function meat(value) {
  return value.toFixed(2).replace(/\B(?=(\d{3})+\.)/g, ',').replace(/\.00$/, '');
}

function fetchPrices(ids) {
  var prices = {};
  if (!ids.length) return prices;

  // Include item 1 so Pricegun can handle a batch with no matching quotes.
  var requested = ids.indexOf(1) === -1 ? ids.concat([1]) : ids;
  try {
    var response = JSON.parse(km.visitUrl(
      'https://pricegun.loathers.net/api/' + requested.join(','), false
    ));
    var records = Array.isArray(response) ? response : [response];

    records.forEach(function (record) {
      if (!record || ids.indexOf(Number(record.itemId)) === -1) return;
      var value = record.value;
      if (value && typeof value.__decimal__ === 'string') {
        value = Number(value.__decimal__);
      }
      if (typeof value !== 'number' || !isFinite(value) || value < 0) return;

      var stamp = Number(record.dateTime);
      prices[Number(record.itemId)] = {
        value: value,
        age: isFinite(stamp) && stamp > 0
          ? Math.max(0, (Date.now() / 1000 - stamp) / 86400)
          : NaN,
        volume: record.volume
      };
    });
  } catch (error) {
    km.print('Pricegun request failed: ' + error);
  }
  return prices;
}

function main() {
  var rows = [];
  var untradeable = [];
  var ids = [];

  function addId(item) {
    var id = km.toInt(item);
    if (ids.indexOf(id) === -1) ids.push(id);
  }

  function addRoute(name, tokens, materialNames) {
    var item = km.toItem(name);
    if (!item.tradeable) {
      untradeable.push(name);
      return;
    }

    var materials = materialNames.map(function (material) {
      return km.toItem(material);
    });
    addId(item);
    materials.forEach(addId);
    rows.push({ name: name, item: item, tokens: tokens, materials: materials });
  }

  SHOP.forEach(function (entry) {
    var name = entry[0];
    var tokens = entry[1];
    addRoute(name, tokens, []);
    if (/ key$/.test(name)) {
      addRoute(name + ' lime', tokens, ['lime']);
      addRoute(name + ' lime pie', tokens, ['lime', 'pie crust']);
    }
  });

  var prices = fetchPrices(ids);
  function quote(item) {
    return prices[km.toInt(item)];
  }

  rows.forEach(function (row) {
    row.sale = quote(row.item);
    var materialCost = 0;
    var missingQuote = !row.sale;

    row.materialText = row.materials.map(function (item) {
      var price = quote(item);
      if (price) {
        materialCost += price.value;
        return String(item) + ' (' + meat(price.value) + ')';
      }
      missingQuote = true;
      return String(item) + ' (no quote)';
    }).join(', ');

    if (!missingQuote) {
      row.rate = (row.sale.value - materialCost) / row.tokens;
    }
  });

  rows.sort(function (a, b) {
    if (a.rate === undefined && b.rate !== undefined) return 1;
    if (b.rate === undefined && a.rate !== undefined) return -1;
    if (a.rate !== b.rate) return b.rate - a.rate;
    return a.name.localeCompare(b.name);
  });

  km.print('Net Meat per token = (Pricegun sale value - material cost) / tokens.');
  km.print('Cooking turns are excluded. Pies require fancy cooking.');

  var html = '<table border="1" cellpadding="4"><tr><th>#</th><th>Sell</th>' +
    '<th>Tokens</th><th>Pricegun sale value</th><th>Materials (Meat)</th>' +
    '<th>Net Meat/token</th><th>Sale quote age / volume</th></tr>';

  rows.forEach(function (row, index) {
    var ranked = row.rate !== undefined;
    var sale = row.sale;
    var quoteInfo = sale
      ? (isFinite(sale.age) ? sale.age.toFixed(1) + 'd' : '?') +
        ' / ' + (typeof sale.volume === 'number' ? sale.volume : '?')
      : '—';

    html += '<tr><td>' + (ranked ? index + 1 : '—') + '</td><td>' +
      escapeHtml(row.name) + '</td><td>' + row.tokens + '</td><td>' +
      (sale ? meat(sale.value) : 'No quote') + '</td><td>' +
      escapeHtml(row.materialText || '—') + '</td><td>' +
      (ranked ? meat(row.rate) : '—') + '</td><td>' +
      escapeHtml(quoteInfo) + '</td></tr>';
  });

  km.printHtml(html + '</table>');
  if (untradeable.length) {
    km.print('Untradeable: ' + untradeable.join(', '));
  }
}

exports.main = main;