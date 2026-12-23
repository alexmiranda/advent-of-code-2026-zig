const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const example1 = @embedFile("example1.txt");
const example2 = @embedFile("example2.txt");
const example3 = @embedFile("example3.txt");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buffer);
    var stdout = &stdout_writer.interface;

    const input = "day09/input.txt";
    var input_file = std.Io.Dir.cwd().openFile(io, input, .{ .mode = .read_only }) catch |err| switch (err) {
        error.FileNotFound => @panic("Input file " ++ input ++ " is missing"),
        else => std.debug.panic("{any}", .{err}),
    };
    defer input_file.close(io);

    var buf: [64 * 1024]u8 = undefined;
    var reader = input_file.reader(io, &buf);
    var mainboard: Mainboard = try .initParse(gpa, &reader.interface);
    defer mainboard.deinit(gpa);

    const answer_p1 = mainboard.repair();
    try stdout.print("Part 1: {d}\n", .{answer_p1});
    try stdout.flush();
}

const Edge = enum(u4) {
    // zig fmt: off
    above  = 0b0001,
    right  = 0b0010,
    bottom = 0b0100,
    left   = 0b1000,
    // zig fmt: on
    _,

    inline fn opposite(self: Edge) Edge {
        return @fromBackingInt(std.math.rotr(u4, @backingInt(self), 2));
    }
};

const Shape = enum(u4) {
    // zig fmt: off
    obstruction = 0b0000, // #
    damaged     = 0b1111, // .
    vertical    = 0b0101, // |
    horizontal  = 0b1010, // -
    below_right = 0b0110, // F
    below_left  = 0b1100, // 7
    above_right = 0b0011, // L
    above_left  = 0b1001, // J
    // zig fmt: on

    fn fromGlyph(glyph: u8) Shape {
        return switch (glyph) {
            '#' => .obstruction,
            '.' => .damaged,
            '|' => .vertical,
            '-' => .horizontal,
            'F' => .below_right,
            '7' => .below_left,
            'L' => .above_right,
            'J' => .above_left,
            else => std.debug.panic("invalid glyph: {c}", .{glyph}),
        };
    }

    inline fn connects(self: Shape, edges: Edge) bool {
        if (self == .obstruction or self == .damaged) return false;
        const shape_mask: u4 = @backingInt(self);
        const edges_mask: u4 = @backingInt(edges);
        return shape_mask & edges_mask == edges_mask;
    }

    inline fn basePrintTime(self: Shape) u8 {
        return switch (self) {
            .vertical => 2,
            .horizontal => 3,
            .below_right => 5,
            .below_left => 7,
            .above_right => 11,
            .above_left => 13,
            else => 0,
        };
    }
};

// Packed mask for:
// required: bits 0..3 (edges that must connect)
// forbidden: bits 4..7 (edges that cannot connect)
const Constraints = packed struct(u8) {
    required: u4 = 0,
    forbidden: u4 = 0,

    inline fn key(self: Constraints) u8 {
        return (@as(u8, self.required) << 4) | @as(u8, self.forbidden);
    }
};

const Mainboard = struct {
    tiles: [:.obstruction]Shape,
    width: u8,
    print_time: u64,

    // precomputed lookup table indexed by required (high 4 bits) and forbidden (low 4 bits)
    const shape_lookup = blk: {
        @setEvalBranchQuota(2000);
        var table: [256]?Shape = @splat(null);
        for (0..256) |key| {
            const req: u4 = @truncate(key >> 4);
            const forb: u4 = @truncate(key);
            if (req & forb != 0) continue;

            // find the single matching shape, given the constraints, if any
            var match: ?Shape = null;
            for (std.enums.values(Shape)) |shape| {
                if (shape == .obstruction or shape == .damaged) continue;
                const mask = @backingInt(shape);
                if ((mask & req) == req and (mask & forb) == 0) {
                    if (match == null) {
                        match = shape;
                    } else {
                        match = null;
                        break;
                    }
                }
            }
            table[key] = match;
        }
        break :blk table;
    };

    fn initParse(gpa: Allocator, reader: *Reader) !Mainboard {
        var line = reader.takeDelimiterExclusive('\n') catch |err| switch (err) {
            error.EndOfStream => "",
            else => return err,
        };

        const width = line.len;
        var tiles = try gpa.allocSentinel(Shape, width * width, .obstruction);
        errdefer gpa.free(tiles);

        var slide: u16 = 0;
        var row: u8 = 1;
        var print_time: u64 = 0;
        while (line.len > 0) : (row += 1) {
            reader.toss(1);
            for (line, 0..) |glyph, col| {
                tiles[slide] = .fromGlyph(glyph);
                print_time += tiles[slide].basePrintTime() * (row + col * 1000);
                slide += 1;
            }
            line = reader.take(width) catch |err| switch (err) {
                error.EndOfStream => break,
                else => return err,
            };
        }

        return .{ .tiles = tiles, .width = @truncate(width), .print_time = print_time };
    }

    fn deinit(self: *Mainboard, gpa: Allocator) void {
        gpa.free(self.tiles);
    }

    fn repair(self: *Mainboard) u64 {
        var print_time: u64 = self.print_time;
        var changed = true;
        while (changed) {
            changed = false;
            for (self.tiles, 0..) |tile, i| {
                if (tile != .damaged) continue;
                // repair demaged tile if possible
                const c = self.constraints(@intCast(i));
                if (shape_lookup[c.key()]) |matching_shape| {
                    self.tiles[i] = matching_shape;
                    const row = i / self.width + 1;
                    const col = i % self.width;
                    print_time += matching_shape.basePrintTime() * (row + col * 1000);
                    changed = true;
                }
            }
        }
        return print_time;
    }

    fn constraints(self: *const Mainboard, tile_index: u16) Constraints {
        const index: i16 = @bitCast(tile_index);
        var result: Constraints = .{};
        const w: i16 = self.width;
        const dirs = [_]Edge{ .above, .right, .bottom, .left };
        const deltas = [_]i16{ -w, 1, w, -1 };
        for (dirs, deltas) |edge, delta| {
            const neighbour_index = index + delta;
            if (neighbour_index < 0 or neighbour_index >= self.tiles.len) {
                result.forbidden |= @backingInt(edge);
                continue;
            }
            const rem = @mod(neighbour_index, w);
            if ((edge == .left and rem == w - 1) or (edge == .right and rem == 0)) {
                result.forbidden |= @backingInt(edge);
                continue;
            }

            const neighbour = self.tiles[@intCast(neighbour_index)];
            switch (neighbour) {
                .obstruction => result.forbidden |= @backingInt(edge),
                .damaged => {},
                else => {
                    if (neighbour.connects(edge.opposite())) {
                        result.required |= @backingInt(edge);
                    } else {
                        result.forbidden |= @backingInt(edge);
                    }
                },
            }
        }
        return result;
    }

    pub fn format(self: Mainboard, w: *std.Io.Writer) std.Io.Writer.Error!void {
        const width = self.width;
        for (0..width) |row| {
            for (self.tiles[row * width .. row * width + width]) |shape| {
                try w.writeByte(switch (shape) {
                    .obstruction => '#',
                    .damaged => '.',
                    .vertical => '|',
                    .horizontal => '-',
                    .below_right => 'F',
                    .below_left => '7',
                    .above_right => 'L',
                    .above_left => 'J',
                });
            }
            try w.writeByte('\n');
        }
    }
};

test "part 1" {
    const gpa = std.testing.allocator;

    {
        var reader: Reader = .fixed(example1);
        var mainboard: Mainboard = try .initParse(gpa, &reader);
        defer mainboard.deinit(gpa);
        // std.debug.print("{f}\n", .{mainboard});
        try std.testing.expectEqual(290521, mainboard.repair());
        // std.debug.print("{f}", .{mainboard});
    }
    {
        var reader: Reader = .fixed(example2);
        var mainboard: Mainboard = try .initParse(gpa, &reader);
        defer mainboard.deinit(gpa);
        // std.debug.print("{f}\n", .{mainboard});
        try std.testing.expectEqual(50104, mainboard.repair());
        // std.debug.print("{f}", .{mainboard});
    }
    {
        var reader: Reader = .fixed(example3);
        var mainboard: Mainboard = try .initParse(gpa, &reader);
        defer mainboard.deinit(gpa);
        // std.debug.print("{f}\n", .{mainboard});
        try std.testing.expectEqual(1853455, mainboard.repair());
        // std.debug.print("{f}", .{mainboard});
    }
}

test "part 2" {
    return error.SkipZigTest;
}
