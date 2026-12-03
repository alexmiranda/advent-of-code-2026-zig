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
const example11 = @embedFile("example11.txt");
const example12 = @embedFile("example12.txt");
const example13 = @embedFile("example13.txt");
const example14 = @embedFile("example14.txt");
const example15 = @embedFile("example15.txt");
const example16 = @embedFile("example16.txt");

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
    const answer_p2 = map.countSquaresRot();
    try stdout.print("Part 2: {d}\n", .{answer_p2});
    try stdout.flush();
}

const ForestMap = struct {
    bitset: std.DynamicBitSetUnmanaged,
    width: u8,

    fn initBuffer(gpa: Allocator, buf: []const u8) !ForestMap {
        var reader: Reader = .fixed(buf);
        return .initParse(gpa, &reader);
    }

    fn initParse(gpa: Allocator, reader: *Reader) !ForestMap {
        var line = try reader.takeDelimiterExclusive('\n');
        const width = line.len;

        var bitset: std.DynamicBitSetUnmanaged = try .initEmpty(gpa, width * width);
        errdefer bitset.deinit(gpa);

        var slide: usize = 0;
        for (0..width) |_| {
            reader.toss(1);
            for (line) |c| {
                switch (c) {
                    '#' => bitset.set(slide),
                    else => {},
                }
                slide += 1;
            }
            line = reader.take(width) catch |err| switch (err) {
                error.EndOfStream => break,
                else => return err,
            };
        }

        return .{ .bitset = bitset, .width = @intCast(width) };
    }

    fn deinit(self: *ForestMap, gpa: Allocator) void {
        self.bitset.deinit(gpa);
    }

    fn countSquares(self: ForestMap) u16 {
        var count: u16 = 0;
        var it = self.bitset.iterator(.{});
        const width = self.width;
        while (it.next()) |tl| {
            const row = tl / width;
            const col = tl % width;
            if (col == width - 1) continue;

            for (tl + 1..tl + width - @max(row, col)) |tr| {
                if (!self.bitset.isSet(tr)) continue;
                const sz = tr - tl;
                const bl = tl + sz * width;
                const br = bl + sz;

                if (self.bitset.isSet(bl) and self.bitset.isSet(br)) {
                    // std.debug.print("tl={d} tr={d} bl={d} br={d} sz={d}\n", .{ tl, tr, bl, br, sz });
                    count += 1;
                }
            }
        }
        return count;
    }

    fn countSquaresRot(self: ForestMap) u16 {
        var count: u16 = 0;
        const width = self.width;

        var it = self.bitset.iterator(.{});
        while (it.next()) |x| {
            const xr, const xc = translateCoordinate(x, width);
            if (xc == width - 1) continue;

            const last_y = lastY(xr, xc, width);
            // const yyr, const yyc = translateCoordinate(last_y, width);
            // std.debug.print("x={d} (row={d}, col={d}); y={d} (row={d}, col={d}); width={d}\n", .{ x, xr, xc, last_y, yyr, yyc, width });
            for (x + 1..last_y + 1) |y| {
                if (!self.bitset.isSet(y)) continue;

                const yr, const yc = translateCoordinate(y, width);
                const dr, const dc = .{ yr - xr, yc - xc };
                const zr, const zc = .{ xr + dc, xc - dr };
                const wr, const wc = .{ yr + dc, yc - dr };

                if (zr < 0 or zr >= width or zc < 0 or zc >= width or
                    wr < 0 or wr >= width or wc < 0 or wc >= width) continue;

                const z = translateIndex(zr, zc, width);
                const w = translateIndex(wr, wc, width);
                // if (dr < 0) std.debug.print("dr < 0! dr={d}", .{dr});
                // if (manhattan(xr, xc, yr, yc) != manhattan(xr, xc, zr, zc)) @panic("dist(x, y) != dist(x, z)");
                // if (manhattan(xr, xc, yr, yc) != manhattan(zr, zc, wr, wc)) @panic("dist(x, y) != dist(z, w)");
                // if (w < z) @panic("w < z!");

                // x must be the lowest-index corner, so each square is found exactly once
                if (x >= z) continue;

                if (self.bitset.isSet(z) and self.bitset.isSet(w)) {
                    count += 1;
                }
            }
        }
        return count;
    }

    fn lastY(xr: i16, xc: i16, width: u8) usize {
        const last_row = xr + @min(xc, width - xr - 1);
        const last_y = last_row * width + (width - 1) - @max(0, last_row - xc);
        return @intCast(last_y);
    }

    fn translateCoordinate(index: usize, width: u8) struct { i16, i16 } {
        const i: i16 = @intCast(index);
        const row: i16 = @divFloor(i, width);
        const col: i16 = @mod(i, width);
        return .{ row, col };
    }

    fn translateIndex(row: i16, col: i16, width: u8) usize {
        const r: usize = @intCast(row);
        const c: usize = @intCast(col);
        return r * width + c;
    }

    fn manhattan(r1: i16, c1: i16, r2: i16, c2: i16) u16 {
        return @abs(r1 - r2) + @abs(c1 - c2);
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
    const gpa = std.testing.allocator;
    try testPart2(gpa, example1, 1);
    try testPart2(gpa, example11, 1);
    try testPart2(gpa, example12, 1);
    try testPart2(gpa, example13, 1);
    try testPart2(gpa, example14, 6);
    try testPart2(gpa, example15, 6);
    try testPart2(gpa, example4, 5);
    try testPart2(gpa, example16, 196);
}

fn testPart2(gpa: Allocator, example: []const u8, expected_answer: u8) !void {
    var map: ForestMap = try .initBuffer(gpa, example);
    defer map.deinit(gpa);
    try std.testing.expectEqual(expected_answer, map.countSquaresRot());
}
