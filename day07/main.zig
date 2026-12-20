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

    const answer_p2 = (try guide.find(gpa, "X")).?;
    try stdout.print("Part 2: {f}\n", .{answer_p2});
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
        // assign a dense variable id to every name mentioned anywhere in the instructions.
        // including offset ref and halfway endpoints because some names appear only as refs and never as a subject
        var ids: std.StringHashMapUnmanaged(u16) = .empty;
        defer ids.deinit(gpa);

        var it = self.index.iterator();
        while (it.next()) |entry| {
            try ensureId(gpa, &ids, entry.key_ptr.*);
            for (entry.value_ptr.*) |fact| switch (fact) {
                .point => {},
                .offset_point => |offset_point| try ensureId(gpa, &ids, offset_point.ref),
                .halfway_point => |halfway_point| {
                    try ensureId(gpa, &ids, halfway_point.a);
                    try ensureId(gpa, &ids, halfway_point.b);
                },
            };
        }

        const target_id = ids.get(target) orelse return null;

        // each fact is a linear equation in x and in y, so we solve each axis
        // independently over the same variable set.
        const xs = try self.solveAxis(gpa, &ids, .x);
        defer gpa.free(xs);

        const ys = try self.solveAxis(gpa, &ids, .y);
        defer gpa.free(ys);

        const x = xs[target_id] orelse return null;
        const y = ys[target_id] orelse return null;
        return .{
            .x = @intFromFloat(@round(x)),
            .y = @intFromFloat(@round(y)),
        };
    }

    fn ensureId(gpa: Allocator, ids: *std.StringHashMapUnmanaged(u16), name: []const u8) !void {
        const gop = try ids.getOrPut(gpa, name);
        if (!gop.found_existing) gop.value_ptr.* = @truncate(ids.count() - 1);
    }

    /// Solve one coordinate axis as a linear system A*x = b.
    ///
    /// Each fact contributes one equation (row):
    ///   point(x,y)              =>  name                = value
    ///   offset(dx,dy) from ref  =>  name - ref          = delta
    ///   halfway between a and b =>  2*name - a - b      = 0
    fn solveAxis(self: Guide, gpa: Allocator, ids: *const std.StringHashMapUnmanaged(u16), axis: enum { x, y }) ![]?f64 {
        const m = self.facts.len;
        const n = ids.count() + 1;
        const cols = n + 1; // n coefficients + rhs
        const matrix = try gpa.alloc(f64, m * cols);
        defer gpa.free(matrix);
        @memset(matrix, 0);

        // emit one equation per original fact
        var row_index: u16 = 0;
        var it = self.index.iterator();
        while (it.next()) |entry| {
            const name = entry.key_ptr.*;
            const id = ids.get(name).?;
            for (entry.value_ptr.*) |fact| {
                const row = matrix[row_index * cols ..][0..cols];
                switch (fact) {
                    .point => |point| {
                        row[id] = 1;
                        row[n] = @floatFromInt(if (axis == .x) point.x else point.y);
                    },
                    .offset_point => |offset_point| {
                        // name = ref + delta  <=>  name - ref = delta
                        row[id] = 1;
                        row[ids.get(offset_point.ref).?] = -1;
                        row[n] = @floatFromInt(if (axis == .x) offset_point.dx else offset_point.dy);
                    },
                    .halfway_point => |halfway_point| {
                        // name = (a + b) / 2  <=>  2 * name - a - b = 0
                        row[id] = 2;
                        row[ids.get(halfway_point.a).?] = -1;
                        row[ids.get(halfway_point.b).?] = -1;
                        row[n] = 0;
                    },
                }
                row_index += 1;
            }
        }
        std.debug.assert(row_index == m);

        // Gauss-Jordan elimination over the augmented matrix
        var row: u16 = 0;
        var col: u16 = 0;
        while (row < m and col < n) {
            // pick a pivot row for this column
            const sel = for (row..m) |r| {
                if (@abs(matrix[r * cols + col]) > 1e-9) {
                    break r;
                }
            } else null;

            if (sel == null) {
                col += 1;
                continue;
            }

            const s = sel.?;
            if (s != row) {
                for (col..cols) |c| std.mem.swap(f64, &matrix[row * cols + c], &matrix[s * cols + c]);
            }

            const piv = matrix[row * cols + col];
            for (col..cols) |c| matrix[row * cols + c] /= piv;

            // eliminate this column from all other rows
            for (0..m) |r| {
                if (r == row) continue;
                const factor = matrix[r * cols + col];
                if (@abs(factor) < 1e-9) continue;
                for (col..cols) |c| matrix[r * cols + c] -= factor * matrix[row * cols + c];
            }

            row += 1;
            col += 1;
        }

        // a variable is uniquely determined when a row reduces to a single
        // nonzero coefficient: coeff * var = rhs
        const out = try gpa.alloc(?f64, n);
        @memset(out, null);
        for (0..m) |r| {
            var pivot_col: ?usize = null;
            var count: usize = 0;
            for (0..n) |c| {
                if (@abs(matrix[r * cols + c]) > 1e-9) {
                    pivot_col = c;
                    count += 1;
                    if (count > 1) break;
                }
            }
            if (count == 1) {
                const pc = pivot_col.?;
                out[pc] = matrix[r * cols + n] / matrix[r * cols + pc];
            }
        }
        return out;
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
