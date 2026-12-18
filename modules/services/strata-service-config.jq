# The jq program the confFile runCommand in strata.nix runs over the package's
# etc/strata/strata.json; $base, $cwd, $env, $extra, $args, $model, $roles, $ctx,
# $ctxflag, $rope, $trained and $ready are bound by that command's --slurpfile /
# --arg / --argjson options. Kept in a file rather than a quoted shell string so
# its text (apostrophes included) needs no escaping.

# rewrite one flag: drop every occurrence of it and the value that follows it, then append
# ours, so a flag repeated in engineArgs cannot win (the engine keeps the last one it sees)
def set_arg($name; $val):
  . as $a
  | [ range(0; $a | length) as $i
      | select($a[$i] != $name and ($i == 0 or $a[$i - 1] != $name))
      | $a[$i] ]
    + [ $name, $val ];
# the context flags: the family's context flag (--max-context for the main engine, --max-ctx for
# strata-q4-lite), plus the yarn scaling setup.py adds past the trained length unless the args
# already choose a rope method. $rope is false for the Qwen4 family, whose engine has no rope flag.
def context_args($tokens; $trained; $rope):
  [ [ $ctxflag, ($tokens | tostring) ] ]
  + (if $rope and $tokens > $trained and (any(.[]; . == "--rope-scaling") | not)
     then [ [ "--rope-scaling", "yarn" ], [ "--rope-scale", ($tokens / $trained | tostring) ] ]
     else []
     end);
def engine_args($base):
  (if $args != null then $args else ($base.args // []) end)
  | (if $ctx == null then [] else context_args($ctx; $trained; $rope) end) as $set
  | reduce $set[] as $kv (.; set_arg($kv[0]; $kv[1]));
$base[0]
  + { cwd: $cwd,
      env: (($base[0].env // {}) + $env),
      args: engine_args($base[0]) }
  + (if $model != null then { model_name: $model } else {} end)
  + (if $roles != null then { gpu_roles: $roles } else {} end)
  + (if $ready != null then { engine_ready_s: $ready } else {} end)
  + $extra
