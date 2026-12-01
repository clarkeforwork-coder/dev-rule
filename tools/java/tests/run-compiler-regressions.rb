#!/usr/bin/env ruby
# 測試正式編譯入口的診斷、特殊路徑及大量參數；Ruby 僅用於本庫。
require 'tmpdir'
require 'fileutils'
require 'open3'
require 'shellwords'
base = File.expand_path('..', __dir__)
jdk = ENV.fetch('JAVA_HOME')
Dir.mktmpdir('compiler-regressions-') do |work|
  wrapper_env = {'DEV_RULE_TOOLS_DIR'=>File.join(work, 'target/dev-rule-tools')}
  classes = File.join(work, 'runner')
  FileUtils.mkdir_p(classes)
  output, status = Open3.capture2e("#{jdk}/bin/javac", '-encoding', 'UTF-8', '-d', classes, "#{base}/ci/compiler/PolicyCompiler.java")
  abort output unless status.success?
  source_dir = File.join(work, '空白 "引號')
  FileUtils.mkdir_p(source_dir)
  source = File.join(source_dir, 'Probe.java')
  File.write(source, "class Probe {\n java.util.List first;\n java.util.List second;\n java.util.List third;\n}\n")
  output_classes = File.join(work, 'output')
  FileUtils.mkdir_p(output_classes)
  argfile = File.join(work, 'input.args')
  quote = ->(arg) { '"' + arg.gsub(/[\\"]/) { |c| '\\' + c } + '"' }
  File.write(argfile, ['-encoding', 'UTF-8', '-d', output_classes, source].map(&quote).join("\n"))
  output, status = Open3.capture2e(wrapper_env, "#{base}/ci/compiler/javac.sh", "@#{argfile}")
  diagnostics = output.lines.grep(/\[rawtypes\]/)
  abort "每行診斷或特殊路徑失敗：#{output}" unless status.exitstatus == 1 && diagnostics.size == 3 && diagnostics.all? { |s| s.include?('[JV-TG-024]') && s.include?(' → rules/') }
  puts 'PASS 正式編譯入口：空白／引號／中文路徑，三筆 raw type 各帶 ID 與錨點'
  abort '政策失敗後殘留 class' unless Dir["#{output_classes}/**/*.class"].empty?
  output, status = Open3.capture2e(wrapper_env, "#{base}/ci/compiler/javac.sh", "@#{argfile}")
  abort "重編未再次阻擋：#{output}" unless status.exitstatus == 1 && output.include?('[JV-TG-024]')
  puts 'PASS 政策失敗清除 class，第二次編譯仍阻擋'
  File.write(source, "class Probe {\n" + (1..150).map { |i| "sun.misc.Unsafe value#{i};\n" }.join + "java.util.List raw;\n}\n")
  output, status = Open3.capture2e(wrapper_env, "#{base}/ci/compiler/javac.sh", '-Xmaxwarns', '1', '-d', output_classes, source)
  abort "大量 Attr 警告截斷政策診斷：#{output}" unless status.exitstatus == 1 && output.lines.any? { |l| l.include?('[rawtypes]') && l.include?('[JV-TG-024]') }
  puts 'PASS 150 筆 Attr 未映射警告後的 rawtypes 仍帶 ID 並阻擋（覆寫消費端上限）'
  processor_dir = File.join(work, 'processor')
  FileUtils.mkdir_p("#{processor_dir}/META-INF/services")
  processor_source = File.join(work, 'ProbeProcessor.java')
  File.write(processor_source, <<~JAVA)
    import java.util.Set;
    import javax.annotation.processing.*;
    import javax.lang.model.SourceVersion;
    import javax.lang.model.element.TypeElement;
    @SupportedAnnotationTypes("*")
    public class ProbeProcessor extends AbstractProcessor {
      public SourceVersion getSupportedSourceVersion() { return SourceVersion.latestSupported(); }
      public boolean process(Set<? extends TypeElement> annotations, RoundEnvironment round) {
        if (!round.processingOver()) {
          try { processingEnv.getFiler().createResource(javax.tools.StandardLocation.CLASS_OUTPUT, "", "processor-ran").openWriter().close(); }
          catch (java.io.IOException e) { throw new RuntimeException(e); }
        }
        return false;
      }
    }
  JAVA
  output, status = Open3.capture2e("#{jdk}/bin/javac", '-d', processor_dir, processor_source)
  abort output unless status.success?
  File.write("#{processor_dir}/META-INF/services/javax.annotation.processing.Processor", "ProbeProcessor\n")
  File.write(source, 'class Probe {}')
  output, status = Open3.capture2e(wrapper_env, "#{base}/ci/compiler/javac.sh", '-classpath', processor_dir, '-d', output_classes, source)
  abort "classpath processor 未執行：#{output}" unless status.success? && File.exist?("#{output_classes}/processor-ran")
  puts 'PASS 未指定 processorpath 時保留 classpath annotation processor 探索'
  fake = File.join(work, 'fake-jdk')

  FileUtils.mkdir_p("#{fake}/bin")
  recorded = File.join(work, 'recorded.args')
  File.write("#{fake}/bin/javac", <<~SH)
    #!/bin/sh
    set -eu
    count=0
    for arg do
      case "$arg" in
        -J*) ;;
        @*) count=$((count + 1)); cp "${arg#@}" #{Shellwords.escape(recorded)} ;;
        *) echo '非 JVM 參數未寫入 argfile' >&2; exit 2 ;;
      esac
    done
    test "$count" = 1
  SH
  File.chmod(0755, "#{fake}/bin/javac")
  arguments = Array.new(30_000) { |i| File.join(source_dir, 'x' * 100, "Source#{i}.java") }
  File.write(argfile, arguments.map(&quote).join("\n"))
  output, status = Open3.capture2e({'JAVA_HOME'=>fake}, "#{jdk}/bin/java", '-cp', classes, 'PolicyCompiler', base, "@#{argfile}")
  abort "大量參數失敗：#{output}" unless status.success? && File.size(recorded) > 3_000_000
  recorded_text = File.read(recorded)
  abort '來源檔參數遺失' unless arguments.all? { |a| recorded_text.include?(quote.call(a)) }
  puts 'PASS 最終 javac argv 僅保留 JVM 選項及一個 argfile；30,000 個來源參數（超過 3 MB）完整保留'
  # 隔離政策測試診斷映射及原始 javac 非零退出碼，不依賴特定 JDK 的 check 集合。
  policy = File.join(work, 'policy')
  FileUtils.mkdir_p(policy)
  %w[profiles javac errorprone].each { |dir| FileUtils.cp_r("#{base}/#{dir}", policy) }
  File.write("#{policy}/rule-map.yml", <<~YAML)
    - id: JV-TEST-001
      tool: javac
      check: -Xlint:fixturewarn
      title: 警告測試
      rule: rules/test.md#warn
      level: warn
      status: partial
    - id: JV-TEST-002
      tool: errorprone
      check: FixtureCandidate
      title: 候選測試
      rule: rules/test.md#candidate
      level: error
      status: candidate
  YAML
  File.write("#{fake}/bin/javac", "#!/bin/sh\nprintf '%s\n' 'Probe.java:1: warning: [fixturewarn] warning' 'Probe.java:2: warning: [FixtureCandidate] candidate'\nexit 0\n")
  output, status = Open3.capture2e({'JAVA_HOME'=>fake}, "#{jdk}/bin/java", '-cp', classes, 'PolicyCompiler', policy)
  abort "warn/candidate 映射失敗：#{output}" unless status.success? && output.include?('[JV-TEST-001]') && !output.include?('[JV-TEST-002]')
  File.write("#{fake}/bin/javac", "#!/bin/sh\necho 'error: invalid flag: --invalid-option'\nexit 2\n")
  output, status = Open3.capture2e({'JAVA_HOME'=>fake}, "#{jdk}/bin/java", '-cp', classes, 'PolicyCompiler', policy)
  abort "javac 退出碼遺失：#{output}" unless status.exitstatus == 2 && output.include?('invalid flag')
  File.write(source, 'class Probe { missing syntax }')
  output, status = Open3.capture2e(wrapper_env, "#{base}/ci/compiler/javac.sh", '-d', output_classes, source)
  abort "一般編譯錯誤退出碼錯誤：#{output}" unless status.exitstatus == 1
  puts 'PASS 已映射 warn 標註且退出 0、candidate 不標註、javac 編譯錯誤／參數錯誤退出碼保留'
  File.write(source, 'class Probe {}')
  output, status = Open3.capture2e("#{jdk}/bin/javac", '-d', output_classes, source)
  abort output unless status.success?
  output, status = Open3.capture2e({'JAVA_TOOL_OPTIONS'=>'-Dfoo=bar'}, "#{base}/build/jdeps.sh", output_classes)
  abort "JAVA_TOOL_OPTIONS 干擾 jdeps：#{output}" unless status.success?
  if File.executable?("#{jdk}/bin/jdeprscan")
    File.write(source, 'class Probe { @Override protected void finalize() {} }')
    output, status = Open3.capture2e("#{jdk}/bin/javac", '-d', output_classes, source)
    abort output unless status.success?
    version = Open3.capture2e("#{jdk}/bin/javac", '-version').first[/javac (?:1\.)?(\d+)/, 1]
    output, status = Open3.capture2e({'JAVA_TOOL_OPTIONS'=>'-Dfoo=bar'}, "#{base}/build/jdeprscan.sh", '--release', version, output_classes)
    abort "overrides 未辨識：#{output}" unless status.exitstatus == 1 && output.include?('overrides deprecated') && output.include?('[JV-VP-021]')
    puts 'PASS JAVA_TOOL_OPTIONS 不干擾 jdeps／jdeprscan；overrides deprecated 以 JV-VP-021 阻擋'
  else
    puts 'PASS JAVA_TOOL_OPTIONS 不干擾 jdeps；SKIP JDK 8 無 jdeprscan'
  end
  # verify.sh 使用真實 JDK 版本解析，替身掃描器記錄收到的 API 資料庫版本。
  verify_base = File.join(work, 'verify')
  FileUtils.mkdir_p(["#{verify_base}/ci/github", "#{verify_base}/build", "#{verify_base}/tests"])
  FileUtils.cp("#{base}/ci/verify.sh", "#{verify_base}/ci/verify.sh")
  %w[helper-cache.sh HelperCache.java].each { |name| FileUtils.cp("#{base}/ci/#{name}", "#{verify_base}/ci/#{name}") }
  FileUtils.cp("#{base}/ci/github/SpotbugsSummary.java", "#{verify_base}/ci/github/SpotbugsSummary.java")
  File.write("#{verify_base}/tests/RulesTemplateTest.class", '')
  File.write("#{verify_base}/cp", '')
  %w[jdeps jdeprscan].each do |tool|
    File.write("#{verify_base}/build/#{tool}.sh", "#!/bin/sh\nprintf '%s\n' \"$*\" >> '#{verify_base}/scan-args'\n")
    File.chmod(0755, "#{verify_base}/build/#{tool}.sh")
  end
  output, status = Open3.capture2e({'JAVA_TOOL_OPTIONS'=>'-Dfoo=bar', 'DEV_RULE_TOOLS_DIR'=>File.join(verify_base, 'target/dev-rule-tools')}, 'sh', "#{verify_base}/ci/verify.sh", output_classes, "#{verify_base}/tests", "#{verify_base}/cp")
  abort "JAVA_TOOL_OPTIONS 干擾 verify：#{output}" unless status.success?
  if File.executable?("#{jdk}/bin/jdeprscan")
    abort 'verify API 版本解析錯誤' unless File.read("#{verify_base}/scan-args").include?("--release #{version}")
  end
  puts 'PASS verify 在 JAVA_TOOL_OPTIONS 下保留正確執行 JDK 版本'
  # 三條拒絕路徑均確認具名錯誤，避免其他初始化錯誤造成假通過。
  verify_command = ['sh', "#{verify_base}/ci/verify.sh"]
  verify_env = {'DEV_RULE_TOOLS_DIR'=>"#{verify_base}/target/dev-rule-tools"}
  empty = "#{verify_base}/empty"; FileUtils.mkdir_p(empty)
  [[output_classes, empty, '缺少專案化 RulesTemplateTest.class'],
   ["#{verify_base}/missing", "#{verify_base}/tests", '缺少 class 目錄'],
   [empty, "#{verify_base}/tests", '沒有可分析的 class']].each do |main, tests, message|
    output, status = Open3.capture2e(verify_env, *verify_command, main, tests, "#{verify_base}/cp")
    abort "verify 拒絕路徑失敗：#{output}" unless status.exitstatus == 2 && output.include?(message)
    puts "PASS verify 拒絕：#{message} exit=2"
  end
  FileUtils.rm_f("#{verify_base}/scan-args")
  output, status = Open3.capture2e(verify_env, *verify_command, output_classes, "#{verify_base}/tests", "#{verify_base}/cp", '--', output_classes, "#{verify_base}/tests")
  abort output unless status.success?
  expected_scans = File.executable?("#{jdk}/bin/jdeprscan") ? 4 : 2
  abort '重複掃描 class 目錄' unless File.readlines("#{verify_base}/scan-args").size == expected_scans
  puts "PASS verify 重複目錄去重：#{expected_scans} 次工具呼叫"
  runner_base = File.join(work, 'missing-policy')
  FileUtils.mkdir_p(["#{runner_base}/ci/github", "#{runner_base}/javac", "#{runner_base}/errorprone"])
  runner = "#{runner_base}/ci/github/run.sh"
  %w[run.sh validate-inputs.sh ArchitectureReports.java].each { |name| FileUtils.cp("#{base}/ci/github/#{name}", "#{runner_base}/ci/github/#{name}") }
  %w[helper-cache.sh HelperCache.java].each { |name| FileUtils.cp("#{base}/ci/#{name}", "#{runner_base}/ci/#{name}") }
  build_stub = "#{work}/build-stub"
  File.write(build_stub, "#!/bin/sh\necho BUILD_STUB\nexit 37\n")
  File.chmod(0755, build_stub)
  runner_env = {'JAVA_VERSION'=>'17', 'BUILD_TOOL'=>'maven', 'MVN_BIN'=>build_stub}
  policies = %w[javac/lint-jdk17.txt errorprone/flags-jdk17.txt]
  policies.each { |name| File.write("#{runner_base}/#{name}", '# available') }
  policies.each do |missing|
    File.delete("#{runner_base}/#{missing}")
    output, status = Open3.capture2e(runner_env, 'sh', runner, chdir: work)
    summary = File.read("#{work}/java-rules-reports/summary.md")
    abort "缺少政策未具名以 2 拒絕：#{output}" unless status.exitstatus == 2 && output.include?(missing) && summary.include?(missing) && !output.include?('BUILD_STUB')
    # 反向驗證：刪除該檢查呼叫後，同一斷言必須不成立。
    mutated = File.read(runner).lines.reject { |line| line.start_with?('require_policy "') && line.include?(missing.split('/').first + '/') }.join
    mutant = "#{runner_base}/ci/github/mutant.sh"; File.write(mutant, mutated)
    mutant_output, mutant_status = Open3.capture2e(runner_env, 'sh', mutant, chdir: work)
    abort '反向驗證未識別移除政策檢查' if mutant_status.exitstatus == 2 && mutant_output.include?(missing)
    abort '反向驗證未抵達建置替身' unless mutant_status.exitstatus == 37 && mutant_output.include?('BUILD_STUB')
    File.write("#{runner_base}/#{missing}", '# available')
    puts "PASS 缺少 #{missing} exit=2；刪除檢查後 exit=37，原斷言失敗"
  end
  output, status = Open3.capture2e(runner_env, 'sh', runner, chdir: work)
  abort "政策正例／退出碼保存失敗：#{output}" unless status.exitstatus == 37 && output.include?('BUILD_STUB') && File.read("#{work}/java-rules-reports/summary.md").include?('verify：退出碼 37')
  puts 'PASS 兩政策存在可抵達建置；tee 保存原命令退出碼 37（後續 architecture 失敗不覆蓋）'
  File.write("#{work}/gradlew", "#!/bin/sh\nprintf '%s\\n' \"$@\"\nexit 37\n")
  File.chmod(0755, "#{work}/gradlew")
  output, status = Open3.capture2e(runner_env.merge('BUILD_TOOL'=>'gradle'), 'sh', runner, chdir: work)
  abort "Gradle runner 參數錯誤或誤報覆寫：#{output}" unless status.exitstatus == 37 && !output.include?('workflow java-version=17') && output.include?('-PdevRuleCompiler=17') && output.include?('-PdevRuleBaseline=on')
  # 只有專案設定與 workflow 不同時才提示覆寫。
  File.write("#{work}/gradle.properties", "devRuleCompiler=11\n")
  output, status = Open3.capture2e(runner_env.merge('BUILD_TOOL'=>'gradle'), 'sh', runner, chdir: work)
  File.delete("#{work}/gradle.properties")
  abort "Gradle runner 未提示版本覆寫：#{output}" unless status.exitstatus == 37 && output.include?('devRuleCompiler=11') && output.include?('-PdevRuleCompiler=17')
  puts 'PASS Gradle runner 明確傳入 compiler=17／baseline=on，僅在設定不同時提示版本優先序'
  # 以握手確認命令尚未結束時，stdout 與 log 都已可觀察。
  release = "#{work}/release-build"
  File.write(build_stub, "#!/bin/sh\necho STREAM_READY\nwhile [ ! -f '#{release}' ]; do sleep 0.1; done\nexit 37\n")
  require 'timeout'
  Open3.popen2e(runner_env, 'sh', runner, chdir: work) do |input, output_stream, process|
    begin
      Timeout.timeout(20) do
        loop { break if output_stream.gets&.include?('STREAM_READY') }
        loop { break if File.read("#{work}/java-rules-reports/verify.log").include?('STREAM_READY'); sleep 0.01 }
        abort '串流前命令已結束' unless process.alive?
        File.write(release, '')
        output_stream.read
        abort '串流退出碼遺失' unless process.value.exitstatus == 37
      end
    ensure
      File.write(release, '')
    end
  end
  puts 'PASS tee 在命令結束前即時輸出並保存 log，退出碼仍為 37'
  # 隔離 run-all 的彙總段，驗證 strict 模式只容許 JDK 8 的 jdeprscan。
  aggregate = File.read("#{base}/tests/run-all.sh").split('if [ "${DEV_RULE_REQUIRE_ALL:-0}" = 1 ]; then', 2).last
  aggregate = 'if [ "${DEV_RULE_REQUIRE_ALL:-0}" = 1 ]; then' + aggregate
  [[1, '17', 'SKIP Maven 缺少工具', 1], [0, '17', 'SKIP Maven 缺少工具', 0],
   [1, '1.8.0', 'SKIP jdeprscan：JDK 8 無此工具', 0],
   [1, '17', 'SKIP jdeprscan：JDK 8 無此工具', 1]].each do |strict, jdk_version, skip, expected|
    File.write("#{work}/stages.txt", skip + "\n")
    output, status = Open3.capture2e({'DEV_RULE_REQUIRE_ALL'=>strict.to_s, 'work'=>work, 'version'=>"java version \"#{jdk_version}\""}, 'bash', '-c', "result=0\n" + aggregate)
    abort "strict SKIP 政策錯誤：#{output}" unless status.exitstatus == expected
  end
  puts 'PASS REQUIRE_ALL 拒絕缺少工具，僅在 JDK 8 放行 jdeprscan'
  if ENV['MVN_BIN']
    project = File.join(work, 'maven')
    FileUtils.mkdir_p("#{project}/src/main/java")
    File.write("#{project}/src/main/java/Probe.java", 'class Probe { java.util.List raw; }')
    require 'cgi'
    File.write("#{project}/pom.xml", <<~XML)
      <project><modelVersion>4.0.0</modelVersion><groupId>example</groupId><artifactId>compiler-regression</artifactId><version>1</version>
      <properties><maven.compiler.source>8</maven.compiler.source><maven.compiler.target>8</maven.compiler.target></properties>
      <build><plugins><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.13.0</version>
      <configuration><fork>true</fork><executable>#{CGI.escapeHTML(base)}/ci/compiler/javac.sh</executable></configuration>
      </plugin></plugins></build></project>
    XML
    2.times do |attempt|
      output, status = Open3.capture2e(ENV.fetch('MVN_BIN'), '-B', 'compile', chdir: project)
      abort "Maven 第 #{attempt + 1} 次未拒絕：#{output}" unless !status.success? && output.include?('[JV-TG-024]') && Dir["#{project}/target/classes/**/*.class"].empty?
    end
    puts 'PASS Maven 連續兩次 compile（不 clean）均拒絕 rawtypes，沒有 class 殘留'
  else
    puts 'SKIP Maven 連續編譯整合：未提供 MVN_BIN'
  end
end
