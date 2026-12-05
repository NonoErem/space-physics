# Counts engine and script errors (warnings too). A script error only aborts the
# function it happens in, so without this a test could still report PASS.
extends Logger

var count := 0
# Script errors only. Tests that expect other errors must not reset this.
var script_count := 0


func _log_error(_function: String, _file: String, _line: int, _code: String,
		_rationale: String, _editor_notify: bool, _error_type: int,
		_script_backtraces: Array[ScriptBacktrace]) -> void:
	count += 1
	if _error_type == ERROR_TYPE_SCRIPT:
		script_count += 1
