const { getProperty, myHash, print, visitUrl } = require("kolmafia");

const heading = "OnlyFax completed your relationship fortune test! Here are your results:<P>";
const score = /^[^<>\r\n]+: (?:100|[0-9]{1,2})%$/;
const reward = /^<center><table class="item"[^>]*><tr>[\s\S]*?You acquire an item: <b>[^<>]+<\/b><\/td><\/tr><\/table><\/center>$/;

function isFortune(mail) {
  if (!mail || mail.type !== "normal" || String(mail.fromid) !== "3690803" ||
      mail.fromname !== "OnlyFax" || !/^[1-9][0-9]*$/.test(String(mail.id))) return false;

  const body = mail.message;
  if (typeof body !== "string" || body.indexOf(heading) !== 0) return false;
  const start = body.indexOf("<center>");
  if (start < 0 || !reward.test(body.slice(start)) ||
      body.indexOf("</center>") !== body.length - "</center>".length) return false;

  const results = body.slice(heading.length, start).split("<br>");
  return results.length === 3 && results.every(function (line) {
    return score.test(line);
  });
}

module.exports.main = function (args) {
  const mode = (args || "preview").trim().toLowerCase();
  if (mode === "login") {
    if (getProperty("onlyFaxCleanupEnabled") !== "true") return;
  } else if (mode !== "preview" && mode !== "delete") {
    print("Usage: onlyfax-cleanup [preview|delete]", "red");
    return;
  }

  try {
    const inbox = JSON.parse(visitUrl("api.php?what=kmail&for=onlyfax-cleanup&count=100"));
    if (!Array.isArray(inbox)) throw new Error("Unexpected inbox response.");
    const matches = inbox.filter(isFortune);
    if (mode === "preview") {
      matches.forEach(function (mail) {
        print("#" + mail.id + " " + mail.localtime + " - " +
          mail.message.slice(heading.length, mail.message.indexOf("<center>")).replace(/<br>/g, ", "));
      });
      print("OnlyFax preview: " + matches.length + " of " + inbox.length + " messages match.");
      return;
    }
    if (!matches.length) {
      if (mode !== "login") print("No OnlyFax fortune results found.");
      return;
    }

    const selected = matches.map(function (mail) { return "sel" + mail.id + "=on"; });
    const response = visitUrl("messages.php?the_action=delete&box=Inbox&pwd=" +
      myHash() + "&" + selected.join("&"), true);
    const confirmation = /<td>(\d+) messages? deleted\.<\/td>/i.exec(response);
    if (!confirmation || Number(confirmation[1]) !== matches.length) {
      print("OnlyFax: could not confirm all deletions. Run onlyfax-cleanup preview to check.", "orange");
      return;
    }
    print("Deleted " + matches.length + " OnlyFax fortune result(s).");
  } catch (error) {
    print("OnlyFax cleanup interrupted. Check your inbox before retrying.", "red");
  }
};
