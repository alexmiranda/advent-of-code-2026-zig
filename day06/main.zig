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

    const input = "day06/input.txt";
    var input_file = std.Io.Dir.cwd().openFile(io, input, .{ .mode = .read_only }) catch |err| switch (err) {
        error.FileNotFound => @panic("Input file " ++ input ++ " is missing"),
        else => std.debug.panic("{any}", .{err}),
    };
    defer input_file.close(io);

    var buf: [4096]u8 = undefined;
    var reader = input_file.reader(io, &buf);
    var graph: Graph = try .initParse(gpa, &reader.interface);
    defer graph.deinit(gpa);

    const answer_p1 = try graph.findCentre(gpa);
    try stdout.print("Part 1: {d}\n", .{answer_p1});

    const known = [_]Graph.Coordinate{
        .{ .row = 47, .col = 30 },
        .{ .row = 29, .col = 59 },
        .{ .row = 56, .col = 35 },
    };
    const answer_p2 = try graph.findCoordinate(gpa, 2026, known);
    try stdout.print("Part 2: {f}\n", .{answer_p2.?});
    try stdout.flush();
}

const Graph = struct {
    edges: std.AutoHashMapUnmanaged(u16, Connection),

    const Connection = struct { nodes: [4]u16 = @splat(0), degree: u8 = 0 };
    const Coordinate = struct {
        row: i16,
        col: i16,

        fn transform(self: Coordinate, row_rot: i16, col_rot: i16, swap: bool) Coordinate {
            const a = if (!swap) self.row else self.col;
            const b = if (!swap) self.col else self.row;
            return .{ .row = a * row_rot, .col = b * col_rot };
        }

        fn dist(self: Coordinate, other: Coordinate) u16 {
            return @abs(self.row - other.row) + @abs(self.col - other.col);
        }

        pub fn format(self: Coordinate, w: *std.Io.Writer) std.Io.Writer.Error!void {
            try w.print("{d},{d}", .{ self.row, self.col });
        }
    };

    fn initParse(gpa: Allocator, reader: *Reader) !Graph {
        var edges: std.AutoHashMapUnmanaged(u16, Connection) = .empty;
        errdefer edges.deinit(gpa);

        var nodes: [4]u16 = undefined;
        var edges_count: u8 = 0;
        while (reader.takeDelimiterInclusive('\n')) |line| {
            if (line.len <= 1) break;
            var it = std.mem.tokenizeScalar(u8, line[0 .. line.len - 1], '-');
            const lid = try std.fmt.parseUnsigned(u16, it.next().?, 10);
            it.index += 1;
            it.delimiter = ',';
            edges_count = 0;
            while (it.next()) |tok| : (edges_count += 1) {
                const cid = try std.fmt.parseUnsigned(u16, tok, 10);
                try connect(gpa, &edges, lid, cid);
                try connect(gpa, &edges, cid, lid);
                nodes[edges_count] = cid;
            }
        } else |err| switch (err) {
            error.EndOfStream => {},
            else => return err,
        }

        return .{ .edges = edges };
    }

    fn deinit(self: *Graph, gpa: Allocator) void {
        self.edges.deinit(gpa);
    }

    fn findCentre(self: *Graph, gpa: Allocator) !u16 {
        var edges = try self.edges.clone(gpa);
        defer edges.deinit(gpa);

        const grid_size = std.math.sqrt(edges.size);
        var perimeter: std.ArrayList(u16) = try .initCapacity(gpa, grid_size * 4 - 4);
        defer perimeter.deinit(gpa);

        // until we are left with only 1 node
        while (edges.count() > 1) {
            perimeter.clearRetainingCapacity();
            var it = edges.iterator();
            while (it.next()) |entry| {
                if (entry.value_ptr.degree < 4) {
                    perimeter.appendAssumeCapacity(entry.key_ptr.*);
                }
            }
            for (perimeter.items) |lid| {
                const v = edges.get(lid).?;
                for (v.nodes[0..v.degree]) |cid| {
                    try disconnect(gpa, &edges, cid, lid);
                }
                _ = edges.remove(lid);
            }
        }

        std.debug.assert(edges.size == 1);
        var key_iterator = edges.keyIterator();
        return key_iterator.next().?.*;
    }

    fn connect(gpa: Allocator, edges: *std.AutoHashMapUnmanaged(u16, Connection), lid: u16, cid: u16) !void {
        const gop = try edges.getOrPut(gpa, lid);
        if (!gop.found_existing) gop.value_ptr.* = .{};
        gop.value_ptr.nodes[gop.value_ptr.degree] = cid;
        gop.value_ptr.degree += 1;
    }

    fn disconnect(gpa: Allocator, edges: *std.AutoHashMapUnmanaged(u16, Connection), lid: u16, cid: u16) !void {
        const gop = try edges.getOrPut(gpa, lid);
        std.debug.assert(gop.found_existing);
        const index = std.mem.findScalar(u16, gop.value_ptr.nodes[0..gop.value_ptr.degree], cid).?;
        std.mem.swap(u16, &gop.value_ptr.nodes[index], &gop.value_ptr.nodes[gop.value_ptr.degree - 1]);
        gop.value_ptr.degree -= 1;
    }

    fn findCoordinate(self: *Graph, gpa: Allocator, target: u16, coords: [3]Coordinate) !?Coordinate {
        // find corners
        const corners = self.findCorners();

        // compute all distances from corner A
        const a = corners[0];
        var da = try self.computeDistances(gpa, a);
        defer da.deinit(gpa);

        // find an adjacent corner and compute all distances to it
        const size = std.math.sqrt(self.edges.size);
        const b = for (corners[1..]) |candidate| {
            if (da.get(candidate) == size - 1) break candidate;
        } else unreachable;
        var db = try self.computeDistances(gpa, b);
        defer db.deinit(gpa);

        // const pa = computeLocalCoordinate(&da, &db, a, size);
        // const pb = computeLocalCoordinate(&da, &db, b, size);
        const p1 = computeLocalCoordinate(&da, &db, 1, size);
        const pt = computeLocalCoordinate(&da, &db, target, size);
        // std.debug.print("pa={any} pb={any} p1={any} pt={any}\n", .{ pa, pb, p1, pt });

        // try all square symmetries
        const variants = [_]struct { i16, i16, bool }{ .{ -1, -1, false }, .{ -1, 1, false }, .{ 1, 1, false }, .{ 1, -1, false }, .{ -1, -1, true }, .{ -1, 1, true }, .{ 1, 1, true }, .{ 1, -1, true } };
        inline for (variants) |variant| {
            const xr, const xc, const swap = variant;
            const t1 = p1.transform(xr, xc, swap);
            const dr = coords[0].row - t1.row;
            const dc = coords[0].col - t1.col;

            const found = inline for (coords[1..], 2..) |coord, i| {
                const lid: u16 = @truncate(i);
                const p = computeLocalCoordinate(&da, &db, lid, size);
                const t = p.transform(xr, xc, swap);
                if (t.row + dr != coord.row or t.col + dc != coord.col) break false;
            } else true;

            if (found) {
                const t = pt.transform(xr, xc, swap);
                return .{ .row = t.row + dr, .col = t.col + dc };
            }
        }

        return null;
    }

    fn computeLocalCoordinate(da: *const std.AutoHashMapUnmanaged(u16, u16), db: *const std.AutoHashMapUnmanaged(u16, u16), lid: u16, size: u32) Coordinate {
        const x: i16 = @bitCast(da.get(lid).?);
        const y: i16 = @bitCast(db.get(lid).?);
        const width: i16 = @intCast(size - 1);
        return .{ .row = @divFloor(x + y - width, 2), .col = @divFloor(x - y + width, 2) };
    }

    fn computeDistances(self: *Graph, gpa: Allocator, src: u16) !std.AutoHashMapUnmanaged(u16, u16) {
        var dist: std.AutoHashMapUnmanaged(u16, u16) = .empty;
        errdefer dist.deinit(gpa);

        const Item = struct { lid: u16, dist: u16 };
        var q: std.ArrayList(Item) = try .initCapacity(gpa, self.edges.size + 1);
        defer q.deinit(gpa);

        try dist.ensureTotalCapacity(gpa, self.edges.size);
        dist.putAssumeCapacity(src, 0);
        q.appendAssumeCapacity(.{ .lid = src, .dist = 0 });
        var head: usize = 0;
        while (head < q.items.len) : (head += 1) {
            const item = q.items[head];
            const conn = self.edges.get(item.lid) orelse continue;
            for (conn.nodes[0..conn.degree]) |lid| {
                const gop = dist.getOrPutAssumeCapacity(lid);
                if (!gop.found_existing) {
                    gop.value_ptr.* = item.dist + 1;
                    q.appendAssumeCapacity(.{ .lid = lid, .dist = item.dist + 1 });
                }
            }
        }

        return dist;
    }

    fn findCorners(self: *Graph) [4]u16 {
        var result: [4]u16 = undefined;
        var it = self.edges.iterator();
        inline for (0..4) |i| {
            while (it.next()) |entry| {
                const conn = entry.value_ptr.*;
                if (conn.degree == 2) {
                    result[i] = entry.key_ptr.*;
                    break;
                }
            }
        }
        return result;
    }
};

test "part 1" {
    const gpa = std.testing.allocator;
    var reader: Reader = .fixed(example);
    var graph: Graph = try .initParse(gpa, &reader);
    defer graph.deinit(gpa);
    try std.testing.expectEqual(6, graph.findCentre(gpa));
}

test "part 2" {
    const gpa = std.testing.allocator;
    var reader: Reader = .fixed(example);
    var graph: Graph = try .initParse(gpa, &reader);
    defer graph.deinit(gpa);
    const known = [_]Graph.Coordinate{ .{ .row = 11, .col = 20 }, .{ .row = 10, .col = 22 }, .{ .row = 12, .col = 20 } };
    const p = (try graph.findCoordinate(gpa, 7, known)).?;
    try std.testing.expectEqual(12, p.row);
    try std.testing.expectEqual(22, p.col);
}
