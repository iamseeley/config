"""simplefin-csv FILE PATTERN [--since YYYY-MM-DD]

Prints the posted transactions of the SimpleFIN accounts whose "<institution>
<account name>" matches PATTERN (a case-insensitive regex) as CSV for hledger
rules: id, date, amount, payee, description, memo. FILE is the JSON that
`notes-sync --source simplefin` saves. Ids are unique only within an account,
so each id is prefixed with a short hash of its account.
"""

import csv
import hashlib
import json
import re
import sys
from datetime import datetime
from pathlib import Path


def main():
    args = sys.argv[1:]
    since = ""
    if "--since" in args:
        i = args.index("--since")
        since = args[i + 1]
        del args[i : i + 2]
    if len(args) != 2:
        sys.exit(__doc__)
    path, pattern = args

    data = json.loads(Path(path).expanduser().read_text())
    # protocol v1 names the institution in account.org, v2 in connections
    connections = {c.get("conn_id"): c.get("name", "") for c in data.get("connections", [])}
    out = csv.writer(sys.stdout)
    out.writerow(["id", "date", "amount", "payee", "description", "memo"])
    for account in data.get("accounts", []):
        org = (account.get("org") or {}).get("name") or connections.get(account.get("conn_id"), "")
        if not re.search(pattern, f"{org} {account.get('name', '')}", re.I):
            continue
        prefix = hashlib.sha1(account["id"].encode()).hexdigest()[:6]
        for t in sorted(account.get("transactions", []), key=lambda t: t.get("posted", 0)):
            if t.get("pending") or not t.get("posted"):
                continue
            date = datetime.fromtimestamp(t["posted"]).date().isoformat()
            if date < since:
                continue
            out.writerow([f"{prefix}-{t['id']}", date, t["amount"], t.get("payee", ""),
                          t.get("description", ""), t.get("memo", "")])


if __name__ == "__main__":
    main()
