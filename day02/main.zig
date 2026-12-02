const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buffer);
    var stdout = &stdout_writer.interface;

    const input = "day02/input.txt";
    var input_file = std.Io.Dir.cwd().openFile(io, input, .{ .mode = .read_only }) catch |err| switch (err) {
        error.FileNotFound => @panic("Input file " ++ input ++ " is missing"),
        else => std.debug.panic("{any}", .{err}),
    };
    defer input_file.close(io);

    var buf: [4096]u8 = undefined;
    var reader = input_file.reader(io, &buf);
    const program = try reader.interface.takeDelimiterExclusive('\n');
    const answer_p1 = travel(program);
    try stdout.print("Part 1: {d}\n", .{answer_p1});
    try stdout.flush();
}

const Waypoint = enum(i8) {
    red = 0,
    orange,
    yellow,
    green,
    blue,
    violet,

    inline fn fromChar(c: u8) Waypoint {
        return switch (c) {
            'r' => .red,
            'o' => .orange,
            'y' => .yellow,
            'g' => .green,
            'b' => .blue,
            'v' => .violet,
            else => std.debug.panic("invalid waypoint: {c}", .{c}),
        };
    }

    inline fn distance(self: Waypoint, other: Waypoint) u8 {
        const delta = @backingInt(other) - @backingInt(self);
        return @bitCast(@mod(delta - 1, 6) + 1);
    }
};

fn travel(program: []const u8) u16 {
    var total_distance: u16 = 0;
    var current: Waypoint = .red;
    for (program) |c| {
        const next: Waypoint = .fromChar(c);
        total_distance += current.distance(next);
        current = next;
    }
    return total_distance;
}

test "part 1" {
    try std.testing.expectEqual(11, travel("roygbv"));
    try std.testing.expectEqual(30, travel("vbgyor"));
    try std.testing.expectEqual(35, travel("vvvvvv"));
}

test "part 2" {
    return error.SkipZigTest;
}
