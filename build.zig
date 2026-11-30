const std = @import("std");

pub fn build(b: *std.Build) !void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    for (1..13) |i| {
        var buf: [5]u8 = undefined;
        _ = try std.fmt.bufPrint(&buf, "day{0d:0>2}", .{i});
        const exe = b.addExecutable(.{
            .name = "aoc2026-" ++ buf,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.pathJoin(&[_][]const u8{ &buf, "main.zig" })),
                .target = target,
                .optimize = optimize,
            }),
        });

        b.installArtifact(exe);

        const run_cmd = b.addRunArtifact(exe);
        run_cmd.step.dependOn(b.getInstallStep());

        run_cmd.addPassthruArgs();

        const run_step = b.step("run-" ++ buf, "Run " ++ buf);
        run_step.dependOn(&run_cmd.step);
    }

    const exe_unit_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    const run_exe_unit_tests = b.addRunArtifact(exe_unit_tests);

    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_exe_unit_tests.step);
}
