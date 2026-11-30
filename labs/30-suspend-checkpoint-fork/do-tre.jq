# Tinh thoi gian restore/checkpoint (ms) tu record "Actor restoring/restored/checkpointing/checkpointed"
# trong log worker. Dau vao: cac dong {time, message} cua MOT Actor (jq -s). Docs: observability/substrate-telemetry
def t: (.time | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601) + ((.time | capture("\\.(?<f>[0-9]+)Z$").f // "0") | ("0." + .) | tonumber);
def cap($a; $b): . as $e | [range(0; $e | length - 1) as $i | select($e[$i].message == $a and $e[$i + 1].message == $b) | (($e[$i + 1] | t) - ($e[$i] | t)) * 1000 | round];
def pct($p): sort | if length == 0 then "-" else .[((length - 1) * $p | floor)] end;
(cap("Actor restoring"; "Actor restored")) as $r | (cap("Actor checkpointing"; "Actor checkpointed")) as $c
| "restore (ms):    n=\($r | length) p50=\($r | pct(0.5)) p95=\($r | pct(0.95)) max=\($r | max // "-") | \($r | join(" "))",
  "checkpoint (ms): n=\($c | length) p50=\($c | pct(0.5)) p95=\($c | pct(0.95)) max=\($c | max // "-") | \($c | join(" "))"
