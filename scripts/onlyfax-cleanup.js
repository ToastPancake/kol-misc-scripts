const { getProperty, myHash, print, visitUrl } = require("kolmafia");

const heading = "OnlyFax completed your relationship fortune test! Here are your results:<P>";
const score = /^[^<>\r\n]+: (?:100|[0-9]{1,2})%$/;
const reward = /^<center><table class="item"[^>]*><tr>[\s\S]*?You acquire an item: <b>[^<>]+<\/b><\/td><\/tr><\/table><\/center>$/;

function rejectionReason(mail) {
  if (String(mail.fromid) !== "3690803") return "sender ID";
  if (mail.fromname !== "OnlyFax") return "sender name";
  if (mail.type !== "normal") return "message type";
  if (!/^[1-9][0-9]*$/.test(String(mail.id))) return "message ID";
  if (typeof mail.message !== "string") return "missing body";

  const body = mail.message;
  if (body.indexOf(heading) !== 0) return "fortune heading";
  const start = body.indexOf("<center>");
  if (start < 0) return "missing reward block";
  if (body.indexOf("</center>") !== body.length - "</center>".length) return "extra reward or trailing content";
  if (!reward.test(body.slice(start))) return "reward markup";

  const results = body.slice(heading.length, start).split("<br>");
  if (results.length !== 3) return "expected three scores";
  for (let i = 0; i < results.length; i++) {
    if (!score.test(results[i])) return "score " + (i + 1);
  }
  return "";
}

module.exports.main = function (args) {
  const mode = (args || "preview").trim().toLowerCase();
  if (mode === "login") {
    if (getProperty("onlyFaxCleanupEnabled") !== "true") return;
  } else if (mode !== "debug" && mode !== "preview" && mode !== "delete") {
    print("Usage: onlyfax-cleanup [preview|debug|delete]", "red");
    return;
  }

  let stage = "fetching inbox";
  try {
    const raw = visitUrl("api.php?what=kmail&for=onlyfax-cleanup&count=100");
    stage = "reading inbox JSON (" + raw.length + " characters)";
    const inbox = JSON.parse(raw);
    if (!Array.isArray(inbox)) throw new Error("Unexpected inbox response.");
    stage = "checking OnlyFax messages";
    const candidates = inbox.filter(function (mail) {
      return mail && (String(mail.fromid) === "3690803" || mail.fromname === "OnlyFax");
    });
    const matches = candidates.filter(function (mail) {
      const reason = rejectionReason(mail);
      if (reason && mode === "debug") print("#" + mail.id + " skipped: " + reason);
      return !reason;
    });
    if (mode === "preview" || mode === "debug") {
      print("Inbox: " + inbox.length + " fetched (requested 100), " + candidates.length + " OnlyFax candidates.");
      if (mode === "debug" && inbox.length) {
        print("First and last returned: " + inbox[0].localtime + " / " + inbox[inbox.length - 1].localtime);
      }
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

    stage = "submitting deletion";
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
    print("OnlyFax cleanup interrupted while " + stage + ". Check your inbox before retrying.", "red");
  }
};
