pub const Group = struct { name: []const u8, fields: []const Field };
pub const Field = struct { name: []const u8, option: []const u8 };
pub const groups: []const Group = &.{
    .{ .name = "SemanticTokens", .fields = &.{.{ .name = "Level", .option = "semantic_tokens" }} },
    .{ .name = "Diagnostics", .fields = &.{
        .{ .name = "EnableChecks", .option = "enable_checks" },
        .{ .name = "UnsafeUndefined", .option = "unsafe_undefined" },
        .{ .name = "Orphans", .option = "orphans" },
        .{ .name = "SuppressedErrors", .option = "suppressed_errors" },
        .{ .name = "EagerSemanticCheck", .option = "eager_semantic_check" },
        .{ .name = "WarnStyle", .option = "warn_style" },
        .{ .name = "HighlightGlobalVarDeclarations", .option = "highlight_global_var_declarations" },
        .{ .name = "PreferAstCheckAsChildProcess", .option = "prefer_ast_check_as_child_process" },
    } },
    .{ .name = "Completion", .fields = &.{
        .{ .name = "Snippets", .option = "enable_snippets" },
        .{ .name = "ArgumentPlaceholders", .option = "enable_argument_placeholders" },
        .{ .name = "LabelDetails", .option = "completion_label_details" },
    } },
    .{ .name = "Hover", .fields = &.{.{ .name = "ShowMemoryLayout", .option = "hover_show_memory_layout" }} },
    .{ .name = "InlayHints", .fields = &.{
        .{ .name = "VariableTypes", .option = "inlay_hints_show_variable_type_hints" },
        .{ .name = "FieldTypes", .option = "inlay_hints_show_struct_literal_field_type" },
        .{ .name = "ParameterNames", .option = "inlay_hints_show_parameter_name" },
        .{ .name = "Builtins", .option = "inlay_hints_show_builtin" },
        .{ .name = "ExcludeSingleArgument", .option = "inlay_hints_exclude_single_argument" },
        .{ .name = "HideRedundantParamNames", .option = "inlay_hints_hide_redundant_param_names" },
        .{ .name = "HideRedundantParamNamesLastToken", .option = "inlay_hints_hide_redundant_param_names_last_token" },
    } },
    .{ .name = "Build", .fields = &.{
        .{ .name = "OnSave", .option = "enable_build_on_save" },
        .{ .name = "Arguments", .option = "build_on_save_args" },
    } },
    .{ .name = "Paths", .fields = &.{
        .{ .name = "Zig", .option = "zig_exe_path" },
        .{ .name = "ZigLibrary", .option = "zig_lib_path" },
        .{ .name = "Builtin", .option = "builtin_path" },
        .{ .name = "Cache", .option = "global_cache_path" },
    } },
};
