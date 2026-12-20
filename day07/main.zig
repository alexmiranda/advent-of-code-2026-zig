const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const example = @embedFile("example.txt");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;

    var stdout_buffer: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buffer);
    var stdout = &stdout_writer.interface;

    const input = "day07/input.txt";
    var input_file = std.Io.Dir.cwd().openFile(io, input, .{ .mode = .read_only }) catch |err| switch (err) {
        error.FileNotFound => @panic("Input file " ++ input ++ " is missing"),
        else => std.debug.panic("{any}", .{err}),
    };
    defer input_file.close(io);

    var buf: [4096]u8 = undefined;
    var reader = input_file.reader(io, &buf);
    var guide: Guide = try .initParse(gpa, &reader.interface);
    defer guide.deinit(gpa);

    const answer_p1 = (try guide.find(gpa, "SHOVEL")).?;
    try stdout.print("Part 1: {f}\n", .{answer_p1});
    try stdout.flush();
}

const Point = struct {
    x: i16,
    y: i16,

    pub fn format(self: Point, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.print("{d},{d}", .{ self.x, self.y });
    }
};

const Fact = union(enum) {
    point: Point,
    offset_point: struct { dx: i16, dy: i16, ref: []const u8 },
    halfway_point: struct { a: []const u8, b: []const u8 },

    inline fn at(x: i16, y: i16) Fact {
        return .{ .point = .{ .x = x, .y = y } };
    }

    inline fn offset(dx: i16, dy: i16, ref: []const u8) Fact {
        return .{ .offset_point = .{ .dx = dx, .dy = dy, .ref = ref } };
    }

    inline fn halfway(a: []const u8, b: []const u8) Fact {
        return .{ .halfway_point = .{ .a = a, .b = b } };
    }
};

const Instruction = struct { name: []const u8, fact: Fact };

const Guide = struct {
    arena: std.heap.ArenaAllocator,
    facts: []const Fact,
    index: std.StringHashMapUnmanaged([]const Fact),

    fn initParse(gpa: Allocator, reader: *Reader) !Guide {
        var arena: std.heap.ArenaAllocator = .init(gpa);
        errdefer arena.deinit();

        // store instructions as SoA: names and facts are stored separately
        var instructions: std.MultiArrayList(Instruction) = .empty;
        defer instructions.deinit(gpa);

        const arena_allocator = arena.allocator();
        while (reader.takeDelimiterInclusive('\n')) |line| {
            // std.debug.print("{s}", .{line});
            var it = std.mem.tokenizeAny(u8, line[0 .. line.len - 1], " ,");
            const loc = it.next() orelse continue;
            const name = try arena_allocator.dupe(u8, loc);
            _ = it.next(); // is
            const tok = it.next().?; // at or between or offset
            if (std.mem.eql(u8, "at", tok)) {
                const x = try std.fmt.parseUnsigned(i16, it.next().?, 10);
                const y = try std.fmt.parseUnsigned(i16, it.next().?, 10);
                try instructions.append(gpa, .{ .name = name, .fact = .at(x, y) });
            } else if (std.mem.eql(u8, "between", tok)) {
                const a = try arena_allocator.dupe(u8, it.next().?);
                _ = it.next(); // and
                const b = try arena_allocator.dupe(u8, it.next().?);
                try instructions.append(gpa, .{ .name = name, .fact = .halfway(a, b) });
            } else {
                const dx = try std.fmt.parseInt(i16, tok, 10);
                const dy = try std.fmt.parseInt(i16, it.next().?, 10);
                _ = it.next(); // from
                const ref = try arena_allocator.dupe(u8, it.next().?);
                try instructions.append(gpa, .{ .name = name, .fact = .offset(dx, dy, ref) });
            }
        } else |err| switch (err) {
            error.EndOfStream => {},
            else => return err,
        }

        // sort the instructions by name
        const sliced = instructions.slice();
        instructions.sortUnstable(struct {
            names: []const []const u8,

            pub fn lessThan(ctx: @This(), i: usize, j: usize) bool {
                return std.mem.order(u8, ctx.names[i], ctx.names[j]) == .lt;
            }
        }{ .names = sliced.items(.name) });

        // group instructions by name
        var index: std.StringHashMapUnmanaged([]const Fact) = .empty;
        errdefer index.deinit(gpa);

        const facts = try gpa.dupe(Fact, sliced.items(.fact));
        var prev: usize = 0;
        var name = sliced.get(0).name;
        for (1..sliced.len) |i| {
            const curr = sliced.get(i).name;
            if (!std.mem.eql(u8, name, curr)) {
                // std.debug.print("{s} {d}\n", .{ name, i - prev });
                try index.put(gpa, name, facts[prev..i]);
                prev = i;
                name = curr;
            }
        }

        // std.debug.print("{s} {d}\n", .{ name, facts.len - prev });
        try index.put(gpa, name, facts[prev..]);

        return .{
            .arena = arena,
            .facts = facts,
            .index = index,
        };
    }

    fn deinit(self: *Guide, gpa: Allocator) void {
        gpa.free(self.facts);
        self.index.deinit(gpa);
        self.arena.deinit();
    }

    fn find(self: Guide, gpa: Allocator, target: []const u8) !?Point {
        var resolved: std.StringHashMapUnmanaged(Point) = .empty;
        defer resolved.deinit(gpa);

        var stack: std.ArrayList([]const u8) = .empty;
        defer stack.deinit(gpa);

        try stack.append(gpa, target);
        while (stack.items.len > 0) {
            const head = stack.items[stack.items.len - 1];
            const facts = self.index.get(head) orelse std.debug.panic("fact not found: {s}", .{head});
            if (facts.len != 1) {
                std.debug.panic("{s} has {d} entries", .{ head, facts.len });
            }
            switch (facts[0]) {
                .point => |point| {
                    try resolved.put(gpa, head, point);
                    _ = stack.pop();
                },
                .offset_point => |offset_point| {
                    const ref = offset_point.ref;
                    const origin = resolved.get(ref) orelse {
                        try stack.append(gpa, ref);
                        continue;
                    };
                    const dx, const dy = .{ offset_point.dx, offset_point.dy };
                    const point: Point = .{ .x = origin.x + dx, .y = origin.y + dy };
                    try resolved.put(gpa, head, point);
                    _ = stack.pop();
                },
                .halfway_point => |halfway_point| {
                    const a, const b = .{ halfway_point.a, halfway_point.b };
                    const point_a = resolved.get(a) orelse {
                        try stack.append(gpa, a);
                        continue;
                    };
                    const point_b = resolved.get(b) orelse {
                        try stack.append(gpa, b);
                        continue;
                    };
                    const x = @divFloor(point_a.x + point_b.x, 2);
                    const y = @divFloor(point_a.y + point_b.y, 2);
                    try resolved.put(gpa, head, .{ .x = x, .y = y });
                    _ = stack.pop();
                },
            }
        }

        return resolved.get(target);
    }
};

test "part 1" {
    const gpa = std.testing.allocator;

    var reader: Reader = .fixed(example);
    var guide: Guide = try .initParse(gpa, &reader);
    defer guide.deinit(gpa);

    const expected: Point = .{ .x = 10185, .y = 13797 };
    const point = try guide.find(gpa, "SHOVEL");
    try std.testing.expectEqual(expected, point);
}

test "part 2" {
    return error.SkipZigTest;
}
