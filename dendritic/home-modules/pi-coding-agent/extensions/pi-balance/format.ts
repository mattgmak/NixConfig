/**
 * Text layout for /balanced-usage and /balanced-route.
 *
 * Every provider row uses the same cell width, so the three windows line up in
 * columns. Window names follow the common set in quota.ts: 5-hour, weekly,
 * monthly.
 */

import type { QuotaWindow, WindowKind } from "./quota.ts";

const LABEL_WIDTH = 2;
const PERCENT_WIDTH = 4;
const RESET_WIDTH = 5;
const BAR_WIDTH = 8;
const PROVIDER_WIDTH = 11;
const MAX_LINE = 74;

const CELL_ORDER: readonly WindowKind[] = ["five_hour", "weekly", "monthly"];
const CELL_LABELS: Record<WindowKind, string> = {
  five_hour: "5h",
  weekly: "w",
  monthly: "m",
};

/** One provider row of the /balanced-usage table. */
export interface UsageRow {
  /** Provider name, padded to PROVIDER_WIDTH. */
  label: string;
  windows: QuotaWindow[];
  /** Rank in the failover order. Omitted for a closed route. */
  rank?: number;
  /** Trailing text: `pick`, `in use`, `closed 9m`, leftover credits. */
  tail?: string;
}

/** Everything /balanced-route shows. */
export interface RouteView {
  title: string;
  /** Routed provider and model, or `none · every route closed`. */
  routed: string;
  /** When and why the route was set. Omit when no route exists. */
  set?: string;
  /** Failover order entries, e.g. `1 opencode-go 21.0%`. */
  order: readonly string[];
}

function bar(percent: number): string {
  const clamped = Math.min(100, Math.max(0, percent));
  const filled = clamped > 0 ? Math.max(1, Math.round((clamped / 100) * BAR_WIDTH)) : 0;
  return "█".repeat(filled) + "░".repeat(BAR_WIDTH - filled);
}

function percentText(percent: number): string {
  return `${Math.round(Math.min(100, Math.max(0, percent)))}%`;
}

/** Time until reset, one unit only: `4m`, `3h`, `9d`. Empty when unknown. */
function resetText(resetAt: number | null, now: number): string {
  if (resetAt === null) return "";
  const ms = resetAt * 1000 - now;
  if (ms <= 0) return "(0m)";
  const minutes = Math.floor(ms / 60_000);
  if (minutes < 60) return `(${minutes}m)`;
  const hours = Math.floor(minutes / 60);
  if (hours < 48) return `(${hours}h)`;
  return `(${Math.floor(hours / 24)}d)`;
}

/**
 * One cell: `5h 12% (3h) █░░░░░░░`.
 *
 * The reset column keeps its width when the time is unknown, so the bars of
 * every row line up.
 */
function cell(kind: WindowKind, window: QuotaWindow | undefined, now: number): string {
  const label = CELL_LABELS[kind].padStart(LABEL_WIDTH);
  const percent = window ? percentText(window.percent) : "--";
  const blocks = window ? bar(window.percent) : "░".repeat(BAR_WIDTH);
  const reset = (window ? resetText(window.resetAt, now) : "").padEnd(RESET_WIDTH);
  return `${label} ${percent.padStart(PERCENT_WIDTH)} ${reset} ${blocks}`;
}

function renderRow(row: UsageRow): string {
  const now = Date.now();
  const cells = CELL_ORDER.map((kind) =>
    cell(kind, row.windows.find((window) => window.kind === kind), now),
  );
  const line = [row.label.padEnd(PROVIDER_WIDTH), ...cells].join(" ").trimEnd();
  const suffix = [row.rank === undefined ? undefined : `#${row.rank}`, row.tail]
    .filter((part) => part !== undefined)
    .join(" ");
  return suffix ? `${line}  ${suffix}` : line;
}

/** Wrap the failover order to MAX_LINE columns, indented past the label. */
function wrapOrder(order: readonly string[]): string[] {
  const indent = "        ";
  const lines: string[] = [];
  let line = "Order  ";
  for (const entry of order) {
    if (line !== "Order  " && line !== indent && `${line}  ${entry}`.length > MAX_LINE) {
      lines.push(line);
      line = indent;
    }
    line = line.endsWith("  ") ? `${line}${entry}` : `${line}  ${entry}`;
  }
  lines.push(line);
  return lines;
}

/** Format the /balanced-usage body. */
export function formatUsage(header: readonly string[], rows: readonly UsageRow[]): string {
  return [...header, "", ...rows.map(renderRow)].join("\n");
}

/** Format the /balanced-route body. */
export function formatRoute(view: RouteView): string {
  const lines = [view.title, `Routed  ${view.routed}`];
  if (view.set) lines.push(`Set     ${view.set}`);
  if (view.order.length > 0) lines.push(...wrapOrder(view.order));
  return lines.join("\n");
}
