const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const example1 = @embedFile("example1.txt");
const example2 = @embedFile("example2.txt");
const example3 = @embedFile("example3.txt");
const example4 = @embedFile("example4.txt");
const example5 = @embedFile("example5.txt");
const example6 = @embedFile("example6.txt");
const example7 = @embedFile("example7.txt");
const example8 = @embedFile("example8.txt");
const example9 = @embedFile("example9.txt");
const example10 = @embedFile("example10.txt");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buffer);
    var stdout = &stdout_writer.interface;

    const input = "day03/input.txt";
    var input_file = std.Io.Dir.cwd().openFile(io, input, .{ .mode = .read_only }) catch |err| switch (err) {
        error.FileNotFound => @panic("Input file " ++ input ++ " is missing"),
        else => std.debug.panic("{any}", .{err}),
    };
    defer input_file.close(io);

    var buf: [4096]u8 = undefined;
    var reader = input_file.reader(io, &buf);
    var map: ForestMap = try .initParse(gpa, &reader.interface);
    defer map.deinit(gpa);

    const answer_p1 = map.countSquares();
    try stdout.print("Part 1: {d}\n", .{answer_p1});
    try stdout.flush();
}

const ForestMap = struct {
    grid: []const u8,
    width: u8,

    fn initBuffer(gpa: Allocator, buf: []const u8) !ForestMap {
        var reader: Reader = .fixed(buf);
        return .initParse(gpa, &reader);
    }

    fn initParse(gpa: Allocator, reader: *Reader) !ForestMap {
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();

        const width = try reader.streamDelimiter(&out.writer, '\n');
        try out.ensureTotalCapacityPrecise(width * width);
        reader.toss(1);

        for (1..width) |_| {
            try reader.streamExact(&out.writer, width);
            _ = reader.discard(.limited(1)) catch |err| switch (err) {
                error.EndOfStream => break,
                else => return err,
            };
        }

        return .{ .grid = try out.toOwnedSlice(), .width = @intCast(width) };
    }

    fn deinit(self: ForestMap, gpa: Allocator) void {
        gpa.free(self.grid);
    }

    fn countSquares(self: ForestMap) u16 {
        var count: u16 = 0;
        const grid = self.grid;
        const len = self.grid.len;
        const width = self.width;
        var pos: usize = 0;
        while (std.mem.indexOfScalarPos(u8, grid[0 .. len - width - 1], pos, '#')) |tl| {
            const col = tl % width;
            if (col == width - 1) {
                pos = tl + 1;
                continue;
            }

            pos = tl + 1;
            while (std.mem.indexOfScalarPos(u8, grid[0 .. tl + width - col], pos, '#')) |tr| {
                const size = tr - tl;
                const bl = tl + size * width;
                const br = bl + size;
                if (br >= len) {
                    pos = tr + 1;
                    continue;
                }

                if (grid[bl] == '#' and grid[br] == '#') {
                    // std.debug.print("tl={d} tr={d} bl={d} br={d} sz={d}\n", .{ tl, tr, bl, br, size });
                    count += 1;
                    pos = tr + 1;
                    continue;
                }
                pos = tr + 1;
            }

            // reset pos back to the next potential top left
            pos = tl + 1;
        }
        return count;
    }
};

test "part 1" {
    const gpa = std.testing.allocator;
    try testPart1(gpa, example1, 1);
    try testPart1(gpa, example2, 1);
    try testPart1(gpa, example3, 1);
    try testPart1(gpa, example4, 1);
    try testPart1(gpa, example5, 2);
    try testPart1(gpa, example6, 2);
    try testPart1(gpa, example7, 2);
    try testPart1(gpa, example8, 2);
    try testPart1(gpa, example9, 5);
    try testPart1(gpa, example10, 30);
}

fn testPart1(gpa: Allocator, example: []const u8, expected_answer: u8) !void {
    var map: ForestMap = try .initBuffer(gpa, example);
    defer map.deinit(gpa);
    try std.testing.expectEqual(expected_answer, map.countSquares());
}

test "part 2" {
    return error.SkipZigTest;
}
