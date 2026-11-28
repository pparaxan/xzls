const std = @import("std");
const zls = @import("xzls");
const Context = @import("../context.zig").Context;

test "ignore file clears check diagnostics without disabling hover" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", allocator);
    defer allocator.free(root);
    var context = try Context.init();
    defer context.deinit();
    const arena = context.arena.allocator();
    const server = context.server;
    server.client_capabilities.supports_publish_diagnostics = true;
    server.config_manager.config.enable_checks = true;
    server.config_manager.config.unsafe_undefined = true;
    const uri = try zls.Uri.fromPath(arena, try std.Io.Dir.path.join(arena, &.{ root, "example.zig" }));
    const ignore_uri = try zls.Uri.fromPath(arena, try std.Io.Dir.path.join(arena, &.{ root, ".xzlsignore" }));
    const source = "pub fn example() u32 { var value: u32 = undefined; value = 1; return value; }";
    try server.document_store.openLspSyncedDocument(uri, source);
    const handle = server.document_store.getHandle(uri).?;
    try zls.diagnostics.generateDiagnostics(server, handle);
    var diagnostics: std.ArrayList(zls.lsp.types.Diagnostic) = .empty;
    try server.diagnostics_collection.collectLspDiagnosticsForDocumentTesting(uri, .@"utf-8", arena, &diagnostics);
    try std.testing.expect(diagnostics.items.len != 0);

    try tmp.dir.writeFile(io, .{ .sub_path = ".xzlsignore", .data = "example.zig\n" });
    try server.sendNotificationSync(arena, "workspace/didChangeWatchedFiles", .{ .changes = &.{.{ .uri = ignore_uri.raw, .type = .Created }} });
    try server.wait_group.await(io);
    diagnostics.clearRetainingCapacity();
    try server.diagnostics_collection.collectLspDiagnosticsForDocumentTesting(uri, .@"utf-8", arena, &diagnostics);
    try std.testing.expectEqual(@as(usize, 0), diagnostics.items.len);
    const hover = try server.sendRequestSync(arena, "textDocument/hover", .{
        .textDocument = .{ .uri = uri.raw },
        .position = .{ .line = 0, .character = 8 },
    });
    try std.testing.expect(hover != null);

    // Ignore rules suppress extra checks, while malformed source still has
    // syntax diagnostics so completion/navigation can recover during editing.
    try server.document_store.refreshLspSyncedDocument(uri, try server.allocator.dupeSentinel(u8, "pub fn broken( {", 0));
    try zls.diagnostics.generateDiagnostics(server, handle);
    diagnostics.clearRetainingCapacity();
    try server.diagnostics_collection.collectLspDiagnosticsForDocumentTesting(uri, .@"utf-8", arena, &diagnostics);
    try std.testing.expect(diagnostics.items.len != 0);
    try server.document_store.refreshLspSyncedDocument(uri, try server.allocator.dupeSentinel(u8, source, 0));

    try tmp.dir.deleteFile(io, ".xzlsignore");
    try server.sendNotificationSync(arena, "workspace/didChangeWatchedFiles", .{ .changes = &.{.{ .uri = ignore_uri.raw, .type = .Deleted }} });
    try server.wait_group.await(io);
    diagnostics.clearRetainingCapacity();
    try server.diagnostics_collection.collectLspDiagnosticsForDocumentTesting(uri, .@"utf-8", arena, &diagnostics);
    try std.testing.expect(diagnostics.items.len != 0);
}

test "project configuration discovers reloads and removes workspace settings" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "generated");
    try tmp.dir.writeFile(io, .{ .sub_path = "xzls.json", .data =
        \\{"Diagnostics":{"UnsafeUndefined":false},"Hover":{"ShowMemoryLayout":false},
        \\ "Overrides":[{"If":{"PathMatch":["generated/**"]},"Completion":{"Snippets":false}}]}
    });
    const root = try tmp.dir.realPathFileAlloc(io, ".", allocator);
    defer allocator.free(root);
    var context = try Context.init();
    defer context.deinit();
    const arena = context.arena.allocator();
    const server = context.server;
    const previous = server.config_manager.impl.configs.get(.lsp_configuration);
    defer server.config_manager.setConfiguration(.lsp_configuration, &previous) catch unreachable;
    try server.config_manager.setConfiguration(.lsp_configuration, &.{ .enable_build_on_save = false });
    const workspace = try zls.Uri.fromPath(arena, root);
    try server.sendNotificationSync(arena, "workspace/didChangeWorkspaceFolders", .{ .event = .{
        .added = &.{.{ .uri = workspace.raw, .name = "test" }},
        .removed = &.{},
    } });
    try std.testing.expect(!server.config_manager.config.unsafe_undefined);
    const ordinary = try zls.Uri.fromPath(arena, try std.Io.Dir.path.join(arena, &.{ root, "main.zig" }));
    const generated = try zls.Uri.fromPath(arena, try std.Io.Dir.path.join(arena, &.{ root, "generated/output.zig" }));
    try std.testing.expect((try server.configForUri(arena, ordinary)).enable_snippets);
    try std.testing.expect(!(try server.configForUri(arena, generated)).enable_snippets);
    try std.testing.expect(!(try server.configForUri(arena, ordinary)).hover_show_memory_layout);
    try tmp.dir.writeFile(io, .{ .sub_path = "xzls.json", .data = "{\"Diagnostics\":{\"UnsafeUndefined\":true}}" });
    const config_uri = try zls.Uri.fromPath(arena, try std.Io.Dir.path.join(arena, &.{ root, "xzls.json" }));
    try server.sendNotificationSync(arena, "workspace/didChangeWatchedFiles", .{ .changes = &.{.{ .uri = config_uri.raw, .type = .Changed }} });
    try std.testing.expect(server.config_manager.config.unsafe_undefined);
    try std.testing.expect((try server.configForUri(arena, generated)).enable_snippets);
    try tmp.dir.deleteFile(io, "xzls.json");
    try server.sendNotificationSync(arena, "workspace/didChangeWatchedFiles", .{ .changes = &.{.{ .uri = config_uri.raw, .type = .Deleted }} });
    try std.testing.expect(server.config_manager.config.hover_show_memory_layout);
}
