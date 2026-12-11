#!/usr/bin/env bash
# Reads the issue reports testers send from "Report an issue" in the app.
#
#   scripts/reports.sh                 list the latest 20 reports
#   scripts/reports.sh list [N]        list the latest N reports
#   scripts/reports.sh get <id>        download one report into ./tmp-reports/<id>/
#                                      (report.json, logs.txt, screenshot-1.jpg …)
#
# The Convex admin key is read from macOS Keychain (kachaow.convex.admin_key)
# and only exported to the Convex CLI; it is never printed.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${REPORTS_DIR:-$PWD/tmp-reports}"
cd "$ROOT/server/convex"
export CONVEX_SELF_HOSTED_URL=https://kachaow-api.walhallaa.com
CONVEX_SELF_HOSTED_ADMIN_KEY="$(security find-generic-password -s kachaow.convex.admin_key -w)"
export CONVEX_SELF_HOSTED_ADMIN_KEY

run() { npx convex run "$@" </dev/null; }

cmd="${1:-list}"
case "$cmd" in
  list)
    n="${2:-20}"
    run reports/reports:list "{\"limit\": $n}" | node -e '
      let s = ""; process.stdin.on("data", (d) => (s += d)).on("end", () => {
        const rows = JSON.parse(s);
        if (!rows.length) { console.log("No reports yet."); return; }
        for (const r of rows) {
          console.log(`${r.id}  ${r.createdAt}  ${r.app}  ${r.platform}  ${r.device}  logs=${Math.round(r.logBytes / 1024)}KB  shots=${r.screenshots}`);
          console.log(`    ${r.description.replace(/\s+/g, " ")}`);
        }
      });'
    ;;
  get)
    id="${2:?usage: scripts/reports.sh get <report id>}"
    dir="$OUT/$id"
    mkdir -p "$dir"
    run reports/reports:get "{\"id\": \"$id\"}" > "$dir/report.json"
    node -e '
      const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
      if (!r) { console.error("No such report."); process.exit(1); }
      if (r.logsInline) require("fs").writeFileSync(process.argv[2] + "/logs.txt", r.logsInline);
      console.log(`${r.createdAtIso}  ${JSON.stringify(r.meta)}`);
      console.log(r.description);
    ' "$dir/report.json" "$dir"
    # Files in storage: large logs, then the screenshots.
    save() { # storageId target
      run reports/reports:download "{\"storageId\": \"$1\"}" | node -e '
        let s = ""; process.stdin.on("data", (d) => (s += d)).on("end", () => {
          const f = JSON.parse(s);
          if (!f) { console.error("  missing file"); return; }
          let out = process.argv[1];
          if (out.endsWith(".img")) out = out.replace(/\.img$/, f.contentType === "image/png" ? ".png" : ".jpg");
          require("fs").writeFileSync(out, Buffer.from(f.base64, "base64"));
          console.log("  saved " + out);
        });' "$2"
    }
    logs_id="$(node -e 'const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")); process.stdout.write(r.logsStorageId || "")' "$dir/report.json")"
    [ -n "$logs_id" ] && save "$logs_id" "$dir/logs.txt"
    i=1
    for sid in $(node -e 'const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")); console.log(r.screenshotIds.join(" "))' "$dir/report.json"); do
      save "$sid" "$dir/screenshot-$i.img"
      i=$((i + 1))
    done
    [ -f "$dir/logs.txt" ] && echo "  logs: $dir/logs.txt ($(wc -c < "$dir/logs.txt" | tr -d ' ') bytes)"
    echo "Report saved in $dir"
    ;;
  *)
    sed -n '2,10p' "$0"; exit 1 ;;
esac
