"""Run one read-only SQL statement against Snowflake and print the rows.

Used only by the ungoverned demo agent. Connection settings come from environment variables:
SNOWFLAKE_ACCOUNT, SNOWFLAKE_USER, SNOWFLAKE_ROLE, SNOWFLAKE_WAREHOUSE, SNOWFLAKE_PRIVATE_KEY_PATH.
The role should only be able to read the raw schema. This script is a second guard, not the first.
"""
import os
import re
import sys

import snowflake.connector
from cryptography.hazmat.primitives import serialization

ALLOWED = re.compile(r"^\s*(select|with|show|describe|desc)\b", re.IGNORECASE)
BLOCKED = re.compile(r"\b(insert|update|delete|merge|drop|alter|create|truncate|grant|revoke|copy|put|call)\b", re.IGNORECASE)
MAX_ROWS = 200


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit('usage: python query.py "SELECT ..."')
    sql = sys.argv[1].strip().rstrip(";")
    if ";" in sql or not ALLOWED.match(sql) or BLOCKED.search(sql):
        sys.exit("Only a single read-only statement (SELECT, WITH, SHOW, DESCRIBE) is allowed.")

    key_path = os.path.expanduser(os.environ.get("SNOWFLAKE_PRIVATE_KEY_PATH", "~/.snowflake/rsa_key.p8"))
    with open(key_path, "rb") as f:
        passphrase = os.environ.get("SNOWFLAKE_PRIVATE_KEY_PASSPHRASE")
        key = serialization.load_pem_private_key(f.read(), password=passphrase.encode() if passphrase else None)
    key_der = key.private_bytes(
        serialization.Encoding.DER, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()
    )

    conn = snowflake.connector.connect(
        account=os.environ["SNOWFLAKE_ACCOUNT"],
        user=os.environ["SNOWFLAKE_USER"],
        role=os.environ.get("SNOWFLAKE_ROLE"),
        warehouse=os.environ.get("SNOWFLAKE_WAREHOUSE"),
        database="FIVETRAN",
        schema="POSTGRES_STAGING",
        private_key=key_der,
    )
    try:
        cur = conn.cursor()
        cur.execute(sql)
        columns = [c[0] for c in cur.description]
        print(" | ".join(columns))
        for row in cur.fetchmany(MAX_ROWS):
            print(" | ".join(str(v) for v in row))
    finally:
        conn.close()


if __name__ == "__main__":
    main()
