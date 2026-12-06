const std = @import("std");
const Allocator = std.mem.Allocator;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buffer);
    var stdout = &stdout_writer.interface;

    var buf: [64]u8 = undefined;
    const input = "day05/input.txt";
    const content = std.Io.Dir.cwd().readFile(io, input, &buf) catch |err| switch (err) {
        error.FileNotFound => @panic("Input file " ++ input ++ " is missing"),
        else => std.debug.panic("{any}", .{err}),
    };

    var buttons_buf: [9]Button = undefined;
    const buttons = parseConfig(&buttons_buf, content);
    const answer_p1 = computeReachableNumbers(buttons);
    try stdout.print("Part 1: {d}\n", .{answer_p1});

    const answer_p2 = try computeReachableNumbersUnlimited(gpa, buttons);
    try stdout.print("Part 2: {d}\n", .{answer_p2});
    try stdout.flush();
}

const Button = union(enum) {
    num: u8,
    mul: u8,
    div: u8,
    rplc: u8,
    oct: void,
    bksp: void,
};

const ReachableInts = std.StaticBitSet(1_000); // 16 x u64

fn computeReachableNumbers(buttons: []Button) u16 {
    var sum: u16 = 0;
    var bitset: ReachableInts = .empty;
    bitset.set(0);
    generateUniqueNumbers(0, 0, buttons, &bitset);
    var it = bitset.iterator(.{});
    while (it.next()) |number| {
        // std.debug.print("{d}\n", .{number});
        sum += @truncate(number);
    }
    return sum;
}

fn generateUniqueNumbers(value: u16, press_count: u8, buttons: []Button, seen: *ReachableInts) void {
    if (press_count == 3) return;
    for (buttons) |button| {
        const next = switch (button) {
            .num => |digit| value * 10 + digit,
            .mul => |multiplier| value * multiplier,
            .div => |divisor| value / divisor,
            .rplc => |rplc| blk: {
                const replacement: [2]u4 = @bitCast(rplc);
                const old: u16 = replacement[0];
                const new: u16 = replacement[1];
                break :blk replace(value, old, new);
            },
            .oct => octal(value),
            .bksp => value / 10,
        };
        // std.debug.print("next={d}\n", .{next});
        seen.set(next);
        generateUniqueNumbers(next, press_count + 1, buttons, seen);
    }
}

fn computeReachableNumbersUnlimited(gpa: Allocator, buttons: []Button) !u64 {
    var sum: u64 = 0;
    var hashset: std.AutoHashMapUnmanaged(u16, void) = .empty;
    defer hashset.deinit(gpa);

    var stack: std.ArrayList(u16) = .empty;
    defer stack.deinit(gpa);
    try stack.append(gpa, 0);

    while (stack.pop()) |value| {
        if (value > 0 and std.math.log10(value) > 3) std.debug.panic("invalid value pushed onto stack: {d}", .{value});
        for (buttons) |button| {
            const next = switch (button) {
                .num => |digit| blk: {
                    var v = std.math.mul(u16, value, 10) catch continue;
                    v = std.math.add(u16, v, digit) catch continue;
                    break :blk v;
                },
                .mul => |multiplier| blk: {
                    break :blk std.math.mul(u16, value, multiplier) catch continue;
                },
                .div => |divisor| value / divisor,
                .rplc => |rplc| blk: {
                    const replacement: [2]u4 = @bitCast(rplc);
                    const old: u16 = replacement[0];
                    const new: u16 = replacement[1];
                    break :blk replace(value, old, new);
                },
                .oct => octal(value),
                .bksp => value / 10,
            };
            // std.debug.print("next={d}\n", .{next});
            if (next > 9999) continue;
            if (try hashset.fetchPut(gpa, next, {}) == null) {
                try stack.append(gpa, next);
            }
        }
    }

    var it = hashset.keyIterator();
    while (it.next()) |number| {
        sum += number.*;
    }
    return sum;
}

fn parseConfig(buf: []Button, input: []const u8) []Button {
    var slide: usize = 0;
    var it = std.mem.tokenizeAny(u8, input, " []\n");
    while (it.next()) |tok| : (slide += 1) {
        buf[slide] = switch (tok[0]) {
            '0'...'9' => |c| blk: {
                const val = c - '0';
                if (tok.len > 1) {
                    var rplc = tok[3] - '0';
                    rplc <<= 4;
                    rplc += val;
                    break :blk .{ .rplc = rplc };
                }
                break :blk .{ .num = val };
            },
            '*' => .{ .mul = tok[1] - '0' },
            '/' => .{ .div = tok[1] - '0' },
            'o' => .oct,
            'b' => .bksp,
            else => std.debug.panic("invalid token: {s}", .{tok}),
        };
    }
    return buf[0..slide];
}

fn replace(value: u16, old: u16, new: u16) u16 {
    if (value == 0) return if (old == 0) new else 0;
    var result = value;
    var rest = value;
    var i: u16 = std.math.log10(value) + 1;
    while (i > 0) : (i -= 1) {
        const power: u16 = std.math.pow(u16, 10, i - 1);
        if (old == rest / power) {
            result += new * power;
            result -= old * power;
        }
        rest %= power;
    }
    return result;
}

fn octal(value: u16) u16 {
    var oct: u16 = 0;
    var quotient = value;
    var place: u16 = 1;
    while (quotient > 0) {
        const remainder = quotient % 8;
        quotient /= 8;
        oct += remainder * place;
        place = std.math.mul(u16, place, 10) catch break;
    }
    return oct;
}

const example = "[9] [*9] [/2] [1->9] [oct] [bksp]";

test "part 1" {
    var buf: [6]Button = undefined;
    const buttons = parseConfig(&buf, example);
    try std.testing.expectEqual(4268, computeReachableNumbers(buttons));
}

test "part 2" {
    const gpa = std.testing.allocator;
    var buf: [6]Button = undefined;
    const buttons = parseConfig(&buf, example);
    try std.testing.expectEqual(35332647, computeReachableNumbersUnlimited(gpa, buttons));
}
