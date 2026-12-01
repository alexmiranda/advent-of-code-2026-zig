const std = @import("std");
const example = @embedFile("example.txt");
const Reader = std.Io.Reader;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buffer);
    var stdout = &stdout_writer.interface;

    const input = "day01/input.txt";
    var input_file = std.Io.Dir.cwd().openFile(io, input, .{ .mode = .read_only }) catch |err| switch (err) {
        error.FileNotFound => @panic("Input file " ++ input ++ " is missing"),
        else => std.debug.panic("{any}", .{err}),
    };
    defer input_file.close(io);

    var buf: [4096]u8 = undefined;
    var reader = input_file.reader(io, &buf);
    const answer_p1 = try commonIds(&reader.interface);
    try stdout.print("Part 1: {d}\n", .{answer_p1});
    try stdout.flush();
}

fn commonIds(reader: *Reader) !u32 {
    var counter: [1000]u16 = @splat(0);
    while (reader.takeDelimiterInclusive('\n')) |tok| {
        if (tok.len <= 1) break;
        const id = try std.fmt.parseUnsigned(u16, tok[0 .. tok.len - 1], 10);
        counter[id] += 1;
    } else |err| switch (err) {
        error.EndOfStream => {},
        else => return err,
    }
    var rank: [3]u16 = @splat(0);
    var ids: [3]u32 = undefined;
    for (counter, 0..) |count, id| {
        if (count >= rank[0]) {
            rank[2] = rank[1];
            rank[1] = rank[0];
            rank[0] = count;
            ids[2] = ids[1];
            ids[1] = ids[0];
            ids[0] = @truncate(id);
        } else if (count >= rank[1]) {
            rank[2] = rank[1];
            rank[1] = count;
            ids[2] = ids[1];
            ids[1] = @truncate(id);
        } else if (count > rank[2]) {
            rank[2] = count;
            ids[2] = @truncate(id);
        }
    }
    return ids[0] * ids[1] * ids[2];
}

test "part 1" {
    var reader: Reader = .fixed(example);
    try std.testing.expectEqual(186276, commonIds(&reader));
}

test "part 2" {
    return error.SkipZigTest;
}
