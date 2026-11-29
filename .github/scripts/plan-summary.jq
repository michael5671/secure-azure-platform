reduce ((.resource_changes // [])[] | select(.mode == "managed") | .change.actions) as $actions (
  {create: 0, update: 0, replace: 0, delete: 0};
  if $actions == ["create"] then .create += 1
  elif $actions == ["update"] then .update += 1
  elif $actions == ["delete", "create"] or $actions == ["create", "delete"] then .replace += 1
  elif $actions == ["delete"] then .delete += 1
  elif $actions == ["no-op"] or $actions == ["read"] then .
  else error("Unsupported managed resource action")
  end
)
