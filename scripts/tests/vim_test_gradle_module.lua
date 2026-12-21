-- Run: nvim --headless -u NONE -i NONE -n -l scripts/tests/vim_test_gradle_module.lua
-- vim-test's Gradle runners take the module from the nearest build.gradle, so a
-- build configured from ONE root build.gradle (Apache Kafka) got a bare
-- `./gradlew test --tests X`: it ran in every subproject and failed each one
-- with "No tests found for given includes" before the real module ran. The
-- `gradle_module` transformation from lua/plugins/editor.lua scopes it to
-- :<module>:test; everything else must pass through unchanged.
local config = vim.fn.getcwd()
local spec
for _, s in ipairs(dofile(config .. "/lua/plugins/editor.lua")) do
    if s[1] == "vim-test/vim-test" then
        spec = s
    end
end
assert(spec and spec.init, "vim-test spec with an init not found in lua/plugins/editor.lua")
spec.init()
assert(vim.g["test#transformation"] == "gradle_module", "transformation is selected")
local transform = vim.g["test#custom_transformations"].gradle_module

local tmp = vim.fn.tempname()
local function write(path, text)
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    vim.fn.writefile(vim.split(text or "", "\n"), path)
end
-- Kafka-like: settings + one root build file, modules without their own.
local kafka = tmp .. "/kafka"
write(kafka .. "/settings.gradle", "include 'streams', 'grp:inner', 'mod'")
write(kafka .. "/build.gradle")
local streams_test = kafka .. "/streams/src/test/java/p/FooTest.java"
write(streams_test)
write(kafka .. "/grp/inner/src/test/kotlin/p/InnerTest.kt")
write(kafka .. "/mod/src/test/java/p/src/SrcTest.java") -- a package dir named src
write(kafka .. "/src/test/java/p/RootTest.java") -- the root project's own test
write(kafka .. "/clients/src/main/java/p/Other.java")
local pct = tmp .. "/pct"
write(pct .. "/settings.gradle", "include 'a%b'")
write(pct .. "/a%b/src/test/java/p/PctTest.java")
local moved = tmp .. "/moved"
write(moved .. "/settings.gradle", "include 'core'\nproject(':core').projectDir = file('modules/core-impl')")
write(moved .. "/modules/core-impl/src/test/java/p/CoreTest.java")

local checks = 0
local function expect(cwd, file, cmd, want, what, last_file)
    vim.cmd.cd(cwd)
    vim.cmd("silent! edit! " .. vim.fn.fnameescape(file))
    vim.g["test#last_position"] = last_file and { file = last_file, line = 1, col = 1 } or vim.NIL
    local got = transform(cmd)
    checks = checks + 1
    assert(got == want, ("%s:\n  got  %s\n  want %s"):format(what, got, want))
end

local nearest = "./gradlew test --tests FooTest.shouldWork"
expect(kafka, streams_test, nearest, "./gradlew :streams:test --tests FooTest.shouldWork", "TestNearest is scoped")
expect(kafka, streams_test, "./gradlew test --tests FooTest", "./gradlew :streams:test --tests FooTest", "TestFile is scoped")
expect(kafka, streams_test, "gradle test --tests FooTest", "gradle :streams:test --tests FooTest", "system gradle too")
expect(kafka, kafka .. "/grp/inner/src/test/kotlin/p/InnerTest.kt", "./gradlew test --tests InnerTest",
    "./gradlew :grp:inner:test --tests InnerTest", "nested module path")
expect(kafka, kafka .. "/mod/src/test/java/p/src/SrcTest.java", "./gradlew test --tests SrcTest",
    "./gradlew :mod:test --tests SrcTest", "first src/ below the root wins")
-- TestLast / <leader>tt from a non-test buffer: vim-test reuses the last
-- position (stored relative to the cwd), not the current buffer.
expect(kafka, kafka .. "/clients/src/main/java/p/Other.java", nearest,
    "./gradlew :streams:test --tests FooTest.shouldWork", "module comes from test#last_position",
    "streams/src/test/java/p/FooTest.java")
-- Opened through a symlinked directory: getcwd() resolves the link, the buffer
-- name keeps it; the roots must still match.
local link = tmp .. "/link"
assert(vim.uv.fs_symlink(kafka, link))
expect(link, link .. "/streams/src/test/java/p/FooTest.java", nearest,
    "./gradlew :streams:test --tests FooTest.shouldWork", "project reached through a symlink")
expect(pct, pct .. "/a%b/src/test/java/p/PctTest.java", "./gradlew test --tests PctTest",
    "./gradlew :a%b:test --tests PctTest", "a % in a directory name is copied literally")

-- Unchanged.
expect(kafka, streams_test, "./gradlew test --tests FooTest -p streams", "./gradlew test --tests FooTest -p streams",
    "vim-test already scoped it with -p")
expect(kafka, streams_test, "./gradlew test", "./gradlew test", "TestSuite")
expect(kafka, streams_test, "./gradlew test --info", "./gradlew test --info", "TestSuite with options keeps every module")
expect(kafka, kafka .. "/src/test/java/p/RootTest.java", "./gradlew test --tests RootTest",
    "./gradlew test --tests RootTest", "root-project test")
expect(moved, moved .. "/modules/core-impl/src/test/java/p/CoreTest.java", "./gradlew test --tests CoreTest",
    "./gradlew test --tests CoreTest", "settings relocates a projectDir: paths are not directories")
expect(tmp, streams_test, nearest, nearest, "cwd outside the build: ./gradlew is another build")
expect(kafka, streams_test, "./mvnw test -Dtest=p.FooTest#shouldWork", "./mvnw test -Dtest=p.FooTest#shouldWork",
    "Maven")
expect(kafka, streams_test, "FOO=1 ./gradlew test --tests FooTest", "FOO=1 ./gradlew test --tests FooTest",
    "env-prefixed command")

vim.fn.delete(tmp, "rf")
print(("vim-test gradle_module checks passed (%d)"):format(checks))
