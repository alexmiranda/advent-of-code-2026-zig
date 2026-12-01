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

    var counter: [1000]u16 = @splat(0);
    try parse(&reader.interface, &counter);
    const answer_p1 = mostCommonIds(&counter);
    try stdout.print("Part 1: {d}\n", .{answer_p1});

    const answer_p2 = leastCommonIds(&counter);
    try stdout.print("Part 2: {d}\n", .{answer_p2});
    try stdout.flush();
}

fn parse(reader: *Reader, counter: []u16) !void {
    while (reader.takeDelimiterInclusive('\n')) |tok| {
        if (tok.len <= 1) break;
        const id = try std.fmt.parseUnsigned(u16, tok[0 .. tok.len - 1], 10);
        counter[id] += 1;
    } else |err| switch (err) {
        error.EndOfStream => {},
        else => return err,
    }
}

fn mostCommonIds(counter: []u16) u32 {
    var rank: [3]u16 = @splat(0);
    var ids: [3]u32 = undefined;
    for (counter, 0..) |count, id| {
        if (count == 0) continue;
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

fn leastCommonIds(counter: []u16) u32 {
    var rank: [3]u16 = @splat(std.math.maxInt(u16));
    var ids: [3]u32 = undefined;
    for (counter, 0..) |count, id| {
        if (count == 0) continue;
        if (count <= rank[0]) {
            rank[2] = rank[1];
            rank[1] = rank[0];
            rank[0] = count;
            ids[2] = ids[1];
            ids[1] = ids[0];
            ids[0] = @truncate(id);
        } else if (count <= rank[1]) {
            rank[2] = rank[1];
            rank[1] = count;
            ids[2] = ids[1];
            ids[1] = @truncate(id);
        } else if (count < rank[2]) {
            rank[2] = count;
            ids[2] = @truncate(id);
        }
    }
    return ids[0] * ids[1] * ids[2];
}

test "part 1" {
    var reader: Reader = .fixed(example);
    var counter: [100]u16 = @splat(0);
    try parse(&reader, &counter);
    try std.testing.expectEqual(186276, mostCommonIds(&counter));
}

test "part 2" {
    var reader: Reader = .fixed(example);
    var counter: [100]u16 = @splat(0);
    try parse(&reader, &counter);
    try std.testing.expectEqual(193050, leastCommonIds(&counter));
}
