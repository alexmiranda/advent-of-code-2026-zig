const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const example = @embedFile("example.txt");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    const arena_allocator = init.arena;
    const arena = arena_allocator.allocator();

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
    var guide: Guide = try .initParse(arena, &reader.interface);
    defer guide.deinit(arena);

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
    offset_point: struct { offset: Point, ref: []const u8 },
    halfway_point: struct { a: []const u8, b: []const u8 },
};

const Guide = struct {
    instructions: std.StringHashMapUnmanaged(Fact),

    fn initParse(arena: Allocator, reader: *Reader) !Guide {
        var instructions: std.StringHashMapUnmanaged(Fact) = .empty;
        errdefer instructions.deinit(arena);

        while (reader.takeDelimiterInclusive('\n')) |line| {
            // std.debug.print("{s}", .{line});
            var it = std.mem.tokenizeAny(u8, line[0 .. line.len - 1], " ,");
            const loc = it.next() orelse continue;
            const key = try arena.dupe(u8, loc);
            _ = it.next(); // is
            const tok = it.next().?; // at or between or offset
            if (std.mem.eql(u8, "at", tok)) {
                const x = try std.fmt.parseUnsigned(i16, it.next().?, 10);
                const y = try std.fmt.parseUnsigned(i16, it.next().?, 10);
                try instructions.put(arena, key, .{ .point = .{ .x = x, .y = y } });
            } else if (std.mem.eql(u8, "between", tok)) {
                const a = try arena.dupe(u8, it.next().?);
                _ = it.next(); // and
                const b = try arena.dupe(u8, it.next().?);
                try instructions.put(arena, key, .{ .halfway_point = .{ .a = a, .b = b } });
            } else {
                const x = try std.fmt.parseInt(i16, tok, 10);
                const y = try std.fmt.parseInt(i16, it.next().?, 10);
                _ = it.next(); // from
                const ref = try arena.dupe(u8, it.next().?);
                try instructions.put(arena, key, .{ .offset_point = .{ .offset = .{ .x = x, .y = y }, .ref = ref } });
            }
        } else |err| switch (err) {
            error.EndOfStream => {},
            else => return err,
        }

        return .{ .instructions = instructions };
    }

    fn deinit(self: *Guide, arena: Allocator) void {
        self.instructions.deinit(arena);
    }

    fn find(self: Guide, gpa: Allocator, target: []const u8) !?Point {
        var resolved: std.StringHashMapUnmanaged(Point) = .empty;
        defer resolved.deinit(gpa);

        var stack: std.ArrayList([]const u8) = .empty;
        defer stack.deinit(gpa);

        try stack.append(gpa, target);
        while (stack.items.len > 0) {
            const head = stack.items[stack.items.len - 1];
            const fact = self.instructions.get(head) orelse std.debug.panic("fact not found: {s}", .{head});
            switch (fact) {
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
                    const dx, const dy = .{ offset_point.offset.x, offset_point.offset.y };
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
    var arena_allocator: std.heap.ArenaAllocator = .init(gpa);
    defer arena_allocator.deinit();
    const arena = arena_allocator.allocator();

    var reader: Reader = .fixed(example);
    var guide: Guide = try .initParse(arena, &reader);
    defer guide.deinit(arena);

    const expected: Point = .{ .x = 10185, .y = 13797 };
    const point = try guide.find(gpa, "SHOVEL");
    try std.testing.expectEqual(expected, point);
}

test "part 2" {
    return error.SkipZigTest;
}
