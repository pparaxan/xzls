comptime {
    _ = @import("helper.zig");

    _ = @import("utility/ast.zig");
    _ = @import("utility/position_context.zig");
    _ = @import("utility/diff.zig");

    _ = @import("lifecycle.zig");

    // TODO Document Synchronization

    // LSP features
    _ = @import("lsp_features/project_config.zig");
    _ = @import("lsp_features/code_lens.zig");
    _ = @import("lsp_features/file_operations.zig");
    _ = @import("lsp_features/formatting.zig");
    _ = @import("lsp_features/build_imports.zig");
    _ = @import("lsp_features/call_hierarchy.zig");
    _ = @import("lsp_features/code_actions.zig");
    _ = @import("lsp_features/completion.zig");
    _ = @import("lsp_features/definition.zig");
    _ = @import("lsp_features/diagnostics.zig");
    _ = @import("lsp_features/document_symbol.zig");
    _ = @import("lsp_features/folding_range.zig");
    _ = @import("lsp_features/hover.zig");
    _ = @import("lsp_features/inlay_hints.zig");
    _ = @import("lsp_features/references.zig");
    _ = @import("lsp_features/selection_range.zig");
    _ = @import("lsp_features/semantic_tokens.zig");
    _ = @import("lsp_features/signature_help.zig");
    _ = @import("lsp_features/ssr.zig");
    _ = @import("lsp_features/workspace_symbols.zig");
}
