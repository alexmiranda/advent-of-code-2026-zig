const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const example1 = @embedFile("example1.txt");
const example2 = @embedFile("example2.txt");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buffer);
    var stdout = &stdout_writer.interface;

    const input = "day04/input.txt";
    var input_file = std.Io.Dir.cwd().openFile(io, input, .{ .mode = .read_only }) catch |err| switch (err) {
        error.FileNotFound => @panic("Input file " ++ input ++ " is missing"),
        else => std.debug.panic("{any}", .{err}),
    };
    defer input_file.close(io);

    var buf: [4096]u8 = undefined;
    var reader = input_file.reader(io, &buf);
    const barcodes = try parse(gpa, &reader.interface);
    defer gpa.free(barcodes);

    const answer_p1 = try part1(gpa, barcodes);
    try stdout.print("Part 1: {d}\n", .{answer_p1});

    const giant_barcode: GiantBarcode = try .initChunks(gpa, barcodes);
    defer giant_barcode.deinit(gpa);
    const answer_p2 = try giant_barcode.reprint(gpa);
    try stdout.print("Part 2: {d}\n", .{answer_p2});

    try stdout.flush();
}

const Colour = enum(u4) {
    @"?" = 0, // illegible
    r, // red
    o, // orange
    y, // yellow
    g, // green
    b, // blue
    v, // violet
};

const Barcode = packed struct {
    // store the instructions as 8 nibbles
    instructions: u32,
    len: u8,
    colour_bitset: u8,
    legible_mask: u8,
    _: u8 = undefined, // padding

    // maximum allowed instruction len
    // in the real input this value is 8, which's optimal
    // in the example: 10, however, the extra two instructions do not affect the result
    const max_instructions = 8;

    const illegible_bit: u8 = @as(u8, 1) << @backingInt(Colour.@"?");

    fn fromSlice(slice: []const u8) Barcode {
        var len: u8 = 0;
        var bitset: u8 = 0;
        var mask: u8 = std.math.maxInt(u8);
        var nibs: [max_instructions]u4 = @splat(0);
        for (slice[0..@min(slice.len, max_instructions)]) |c| {
            const colour = std.meta.stringToEnum(Colour, &[_]u8{c}) orelse std.debug.panic("invalid instruction: {c}", .{c});
            nibs[len] = @backingInt(colour);
            bitset |= @as(u8, 1) << @intCast(@backingInt(colour));
            if (colour == .@"?") mask &= ~(@as(u8, 1) << @intCast(len));
            len += 1;
        }
        return .{
            .instructions = @bitCast(nibs),
            .len = len,
            .colour_bitset = bitset,
            .legible_mask = mask,
        };
    }

    fn reprint(self: Barcode, gpa: Allocator) !u8 {
        // only illegible instructions
        if (self.colour_bitset == illegible_bit) return 1;

        const Candidate = struct {
            pattern: [max_instructions]u8 = @splat(0),
            prefix_len: u8 = 0,

            const Self = @This();

            fn compare(_: void, lhs: Self, rhs: Self) std.math.Order {
                return std.math.order(lhs.prefix_len, rhs.prefix_len);
            }
        };

        const nibs: [max_instructions]u4 = @bitCast(self.instructions);
        const instructions = blk: {
            var vec: @Vector(max_instructions, u8) = @splat(0);
            inline for (0..max_instructions) |i| vec[i] = nibs[i];
            break :blk vec;
        };
        const known: @Vector(max_instructions, bool) = @bitCast(self.legible_mask);

        var pq: std.PriorityQueue(Candidate, void, Candidate.compare) = .empty;
        defer pq.deinit(gpa);

        try pq.push(gpa, .{});
        return while (pq.pop()) |candidate| {
            // check if the template matches the instructions
            const tentative = @select(u8, known, candidate.pattern, instructions);
            if (@reduce(.And, tentative == instructions)) {
                // found!
                return candidate.prefix_len;
            }

            // don't push it
            if (candidate.prefix_len == self.len) continue;

            var remaining = self.colour_bitset & ~illegible_bit;
            // std.debug.print("remaining colours: {b:0>7}\n", .{remaining});
            while (remaining != 0) {
                const colour_index = @ctz(remaining);
                // stop early if colour doesn't match the next position and it ain't illegible
                if (nibs[candidate.prefix_len] != 0 and nibs[candidate.prefix_len] != colour_index) {
                    remaining &= ~(@as(u8, 1) << @intCast(colour_index));
                    continue;
                }
                var bytes: [max_instructions]u8 = @bitCast(candidate.pattern);
                bytes[candidate.prefix_len] = colour_index;
                for (candidate.prefix_len + 1..self.len) |i| {
                    bytes[i] = bytes[i % (candidate.prefix_len + 1)];
                }
                try pq.push(gpa, .{ .pattern = @bitCast(bytes), .prefix_len = candidate.prefix_len + 1 });
                // const colour: Colour = @fromBackingInt(colour_index);
                // std.debug.print("colours={b:0>7} index={d} name={s} len={d}\n", .{ remaining, colour_index, @tagName(colour), candidate.prefix_len + 1 });
                remaining &= ~(@as(u8, 1) << @intCast(colour_index));
            }
        } else unreachable;
    }

    pub fn format(self: Barcode, writer: *std.Io.Writer) !void {
        const nibs: [max_instructions]u4 = @bitCast(self.instructions);
        for (nibs[0..self.len]) |nibble| {
            const colour: Colour = @fromBackingInt(@intCast(nibble));
            _ = try writer.write(@tagName(colour));
        }
        // _ = try writer.print(" [{b:0>7}]", .{self.colour_bitset});
        // _ = try writer.print(" [{b:0>8}]", .{self.legible_mask});
    }
};

const GiantBarcode = struct {
    instructions: []Colour,

    fn initSlice(gpa: Allocator, content: []const u8) !GiantBarcode {
        var instructions: std.ArrayList(Colour) = try .initCapacity(gpa, content.len);
        defer instructions.deinit(gpa);

        for (content) |c| switch (c) {
            '\n' => {},
            else => {
                const colour = std.meta.stringToEnum(Colour, &[_]u8{c}) orelse std.debug.panic("invalid instruction: {c}", .{c});
                instructions.appendAssumeCapacity(colour);
            },
        };

        return .{ .instructions = try instructions.toOwnedSlice(gpa) };
    }

    fn initChunks(gpa: Allocator, chunks: []Barcode) !GiantBarcode {
        var len: u32 = 0;
        for (chunks) |chunk| len += chunk.len;
        var instructions = try gpa.alloc(Colour, len);
        errdefer gpa.free(instructions);

        var slide: u16 = 0;
        for (chunks) |chunk| {
            const nibs: [8]Colour = @bitCast(chunk.instructions);
            @memcpy(instructions[slide .. slide + chunk.len], nibs[0..chunk.len]);
            slide += chunk.len;
        }

        return .{ .instructions = instructions };
    }

    fn deinit(self: GiantBarcode, gpa: Allocator) void {
        gpa.free(self.instructions);
    }

    fn reprint(self: GiantBarcode, gpa: Allocator) !usize {
        const pattern = try gpa.alloc(Colour, self.instructions.len);
        defer gpa.free(pattern);

        outer: for (1..self.instructions.len + 1) |prefix_len| {
            // clear candidate pattern
            @memset(pattern[0..prefix_len], .@"?");

            // checks the instructions against the pattern
            // and update the pattern as it goes
            for (self.instructions, 0..) |colour, i| {
                if (colour == .@"?") continue;
                const pos = i % prefix_len;
                if (pattern[pos] == .@"?") {
                    pattern[pos] = colour;
                } else if (pattern[pos] != colour) {
                    continue :outer;
                }
            }
            return prefix_len;
        }

        // not found, the minimum pattern length is the length of the barcode
        return self.instructions.len;
    }
};

fn parse(gpa: Allocator, reader: *Reader) ![]Barcode {
    var barcodes: std.ArrayList(Barcode) = .empty;
    defer barcodes.deinit(gpa);

    while (reader.takeDelimiterInclusive('\n')) |line| {
        const barcode: Barcode = .fromSlice(line[0 .. line.len - 1]);
        try barcodes.append(gpa, barcode);
    } else |err| switch (err) {
        error.EndOfStream => {},
        else => return err,
    }

    return barcodes.toOwnedSlice(gpa);
}

fn part1(gpa: Allocator, barcodes: []Barcode) !u16 {
    var required_instructions: u16 = 0;
    for (barcodes) |barcode| {
        const answer = try barcode.reprint(gpa);
        // std.debug.print("barcode={f} required={d}\n", .{ barcode, answer });
        required_instructions += answer;
    }
    return required_instructions;
}

test "part 1" {
    const gpa = std.testing.allocator;
    var reader: Reader = .fixed(example1);
    const barcodes = try parse(gpa, &reader);
    defer gpa.free(barcodes);
    try std.testing.expectEqual(16, part1(gpa, barcodes));
}

test "part 2" {
    const gpa = std.testing.allocator;
    var giant_barcode: GiantBarcode = try .initSlice(gpa, example2);
    defer giant_barcode.deinit(gpa);
    try std.testing.expectEqual(16, giant_barcode.reprint(gpa));
}
