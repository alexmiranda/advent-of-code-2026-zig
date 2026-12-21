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

    const input = "day08/input.txt";
    var input_file = std.Io.Dir.cwd().openFile(io, input, .{ .mode = .read_only }) catch |err| switch (err) {
        error.FileNotFound => @panic("Input file " ++ input ++ " is missing"),
        else => std.debug.panic("{any}", .{err}),
    };
    defer input_file.close(io);

    var buf: [64]u8 = undefined;
    var reader = input_file.reader(io, &buf);
    var params: Params = try .initParse(gpa, &reader.interface);
    defer params.deinit(gpa);

    const answer_p1 = try generatePassword(gpa, params);
    defer gpa.free(answer_p1);
    try stdout.print("Part 1: {s}\n", .{answer_p1});

    const answer_p2 = try generatePasswordStrong(gpa, params);
    defer gpa.free(answer_p2);
    try stdout.print("Part 2: {s}\n", .{answer_p2});
    try stdout.flush();
}

const Params = struct {
    seed: []const u8,
    start: u16,
    len: u8,

    fn initParse(gpa: Allocator, reader: *Reader) !Params {
        _ = try reader.discard(.limited(6));
        const seed_s = (try reader.takeDelimiter('\n')).?;
        // std.debug.print("Seed: {s}\n", .{seed_s});
        const seed = try gpa.dupe(u8, seed_s);
        errdefer gpa.free(seed);

        reader.toss(16);
        const start_s = (try reader.takeDelimiter('\n')).?;
        // std.debug.print("Password start: {s}\n", .{start_s});
        const start = try std.fmt.parseUnsigned(u16, start_s, 10);

        reader.toss(17);
        const len_s = (try reader.takeDelimiter('\n')).?;
        // std.debug.print("Password length: {s}\n", .{len_s});
        const len = try std.fmt.parseUnsigned(u8, len_s, 10);

        return .{ .seed = seed, .start = start, .len = len };
    }

    fn deinit(self: *Params, gpa: Allocator) void {
        gpa.free(self.seed);
    }
};

fn generatePassword(gpa: Allocator, params: Params) ![]u8 {
    var buffer = try gpa.alloc(u8, params.start + params.len - 1);
    defer gpa.free(buffer);

    @memcpy(buffer[0..params.seed.len], params.seed);
    var start: u16 = 0;
    var end: u16 = @truncate(params.seed.len);
    var step: u16 = 1;
    while (end < buffer.len) {
        // std.debug.print("{s}\n", .{buffer[0..end]});
        const actual_step = @min(step, buffer.len - end);
        for (0..actual_step) |i| {
            buffer[end] = buffer[start + step - i - 1];
            end += 1;
        }
        start += 1;
        step += 1;
    }

    // std.debug.print("{s}\n", .{buffer});
    return gpa.dupe(u8, buffer[params.start - 1 ..]);
}

fn generatePasswordStrong(gpa: Allocator, params: Params) ![]u8 {
    var buffer = try gpa.alloc(u8, params.len);
    errdefer gpa.free(buffer);

    const offset: u128 = 100_000_000_000_000; // 100 quadrillion
    for (0..params.len) |i| {
        var pos = offset + params.start + i;
        while (pos > params.seed.len) {
            const m = pos - params.seed.len;
            var n = (std.math.sqrt(8 * m + 1) - 1) / 2;
            while (n * (n + 1) / 2 < m) : (n += 1) {}
            const k = m - n * (n - 1) / 2;
            pos = 2 * n - k;
        }
        buffer[i] = params.seed[@intCast(pos - 1)];
    }
    return buffer;
}

test "part 1" {
    const gpa = std.testing.allocator;
    var reader: Reader = .fixed(example);
    var params: Params = try .initParse(gpa, &reader);
    defer params.deinit(gpa);

    const password = try generatePassword(gpa, params);
    defer gpa.free(password);
    try std.testing.expectEqualSlices(u8, "dceacbed", password);
}

test "part 2" {
    const gpa = std.testing.allocator;
    var reader: Reader = .fixed(example);
    var params: Params = try .initParse(gpa, &reader);
    defer params.deinit(gpa);

    const password = try generatePasswordStrong(gpa, params);
    defer gpa.free(password);
    try std.testing.expectEqualSlices(u8, "edebcaac", password);
}
