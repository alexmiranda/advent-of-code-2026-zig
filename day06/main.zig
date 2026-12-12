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
    try stdout.flush();
}

const Graph = struct {
    edges: std.AutoHashMapUnmanaged(u16, Connection),

    const Connection = struct { nodes: [4]u16 = @splat(0), len: u8 = 0 };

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
                if (entry.value_ptr.len < 4) {
                    perimeter.appendAssumeCapacity(entry.key_ptr.*);
                }
            }
            for (perimeter.items) |lid| {
                const v = edges.get(lid).?;
                for (v.nodes[0..v.len]) |cid| {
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
        gop.value_ptr.nodes[gop.value_ptr.len] = cid;
        gop.value_ptr.len += 1;
    }

    fn disconnect(gpa: Allocator, edges: *std.AutoHashMapUnmanaged(u16, Connection), lid: u16, cid: u16) !void {
        const gop = try edges.getOrPut(gpa, lid);
        std.debug.assert(gop.found_existing);
        const index = for (0..gop.value_ptr.len) |i| {
            if (gop.value_ptr.nodes[i] == cid) {
                break i;
            }
        } else unreachable;
        gop.value_ptr.nodes[index] = 0;
        if (index < gop.value_ptr.len - 1) {
            std.mem.swap(u16, &gop.value_ptr.nodes[index], &gop.value_ptr.nodes[gop.value_ptr.len - 1]);
        }
        gop.value_ptr.len -= 1;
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
    return error.SkipZigTest;
}
