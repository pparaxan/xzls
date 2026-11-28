const std = @import("std");
const Context = @import("../context.zig").Context;

test "code lenses resolve reference counts lazily" {
    var context = try Context.init();
    defer context.deinit();
    const arena = context.arena.allocator();
    const uri = try context.addDocument(.{ .source = "fn foo() void {}\nfn caller() void { foo(); }\n" });
    const lenses = (try context.server.sendRequestSync(arena, "textDocument/codeLens", .{ .textDocument = .{ .uri = uri.raw } })).?;
    try std.testing.expectEqual(@as(usize, 2), lenses.len);
    try std.testing.expect(lenses[0].command == null);
    const resolved = try context.server.sendRequestSync(arena, "codeLens/resolve", lenses[0]);
    try std.testing.expectEqualStrings("1 reference", resolved.command.?.title);
    try std.testing.expectEqualStrings("editor.action.showReferences", resolved.command.?.command);
    try std.testing.expectEqual(@as(usize, 1), resolved.command.?.arguments.?[2].array.items.len);
    const unused = try context.server.sendRequestSync(arena, "codeLens/resolve", lenses[1]);
    try std.testing.expectEqualStrings("0 references", unused.command.?.title);
}

test "resolved code lens arguments survive JSON response serialization" {
    var context = try Context.init();
    defer context.deinit();
    const arena = context.arena.allocator();
    const uri = try context.addDocument(.{ .source = "fn foo() void {}\nfn caller() void { foo(); }\n" });
    const lenses = (try context.server.sendRequestSync(arena, "textDocument/codeLens", .{ .textDocument = .{ .uri = uri.raw } })).?;
    for (lenses, 0..) |lens, index| {
        const request = try std.json.Stringify.valueAlloc(arena, .{
            .jsonrpc = "2.0",
            .id = index,
            .method = "codeLens/resolve",
            .params = lens,
        }, .{ .emit_null_optional_fields = false });
        const response_text = (try context.server.sendJsonMessageSync(request)).?;
        defer context.server.allocator.free(response_text);
        const response = try std.json.parseFromSliceLeaky(std.json.Value, arena, response_text, .{});
        const command = response.object.get("result").?.object.get("command").?.object;
        try std.testing.expectEqualStrings("editor.action.showReferences", command.get("command").?.string);
        const arguments = command.get("arguments").?.array.items;
        try std.testing.expectEqual(@as(usize, 3), arguments.len);
        try std.testing.expectEqualStrings(uri.raw, arguments[0].string);
        try std.testing.expectEqual(@as(i64, @intCast(index)), arguments[1].object.get("line").?.integer);
        try std.testing.expectEqual(@as(usize, if (index == 0) 1 else 0), arguments[2].array.items.len);
    }
}
