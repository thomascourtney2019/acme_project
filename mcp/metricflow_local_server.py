"""Minimal read-only MCP server over local MetricFlow (`mf`).

Purpose: let Claude Code query the governed metrics in this repo without a
dbt platform account. It exposes the same idea as the dbt MCP Semantic Layer
tools (list metrics, query a metric) but only through `mf`, so the agent can
never write its own SQL against raw tables.

Not a replacement for the dbt MCP server / dbt platform Semantic Layer.
Run:  python mcp/metricflow_local_server.py     (stdio)
Env:  DBT_PROJECT_DIR (default: repo root), MF_PATH (default: mf)
"""
import os
import re
import subprocess
from pathlib import Path

from mcp.server.fastmcp import FastMCP

PROJECT_DIR = Path(os.environ.get("DBT_PROJECT_DIR", Path(__file__).resolve().parents[1]))
MF = os.environ.get("MF_PATH", "mf")
SAFE = re.compile(r"^[A-Za-z0-9_,.\-: ]+$")          # metric / dimension / saved-query names
WHERE_OK = re.compile(r"^[A-Za-z0-9_{}()'\",.:<>=!\-\s]+$")  # MetricFlow where syntax only

mcp = FastMCP("metricflow-local")


def _mf(args: list[str]) -> str:
    out = subprocess.run([MF, *args], cwd=PROJECT_DIR, capture_output=True, text=True, timeout=120)
    text = (out.stdout + out.stderr).replace("\x1b", "")
    text = re.sub(r"[⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏]\s*[^\n⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏]*?…", "", text)
    if out.returncode != 0:
        return f"mf failed:\n{text[-1500:]}"
    return text.strip()


@mcp.tool()
def list_metrics() -> str:
    """List every governed metric and the dimensions it can be grouped by."""
    return _mf(["list", "metrics"])


@mcp.tool()
def list_saved_queries() -> str:
    """List saved queries (certified questions such as q1_sales)."""
    return _mf(["list", "saved-queries"])


@mcp.tool()
def query_metrics(metrics: str = "", saved_query: str = "", group_by: str = "", where: str = "") -> str:
    """Query governed metrics through MetricFlow. Never writes raw SQL.

    metrics: comma-separated metric names, e.g. "sales"
    saved_query: name of a saved query, e.g. "q1_sales" (use instead of metrics)
    group_by: comma-separated dimensions, e.g. "metric_time__month"
    where: MetricFlow filter, e.g. "{{ TimeDimension('metric_time','day') }} >= '2026-01-01'"
    """
    args = ["query"]
    if saved_query:
        if not SAFE.match(saved_query):
            return "invalid saved_query"
        args += ["--saved-query", saved_query]
    elif metrics:
        if not SAFE.match(metrics):
            return "invalid metrics"
        args += ["--metrics", metrics]
    else:
        return "give metrics or saved_query"
    if group_by:
        if not SAFE.match(group_by):
            return "invalid group_by"
        args += ["--group-by", group_by]
    if where:
        if not WHERE_OK.match(where):
            return "invalid where"
        args += ["--where", where]
    return _mf(args)


if __name__ == "__main__":
    mcp.run()
