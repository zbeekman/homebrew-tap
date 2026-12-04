class CsRooflineToolkit < Formula
  include Language::Python::Shebang

  desc "Empirical Roofline Tool (ERT) and Roofline Visualizer"
  homepage "https://amcr.lbl.gov/departments/computer-science-department/ppan/roofline-performance-model/empirical-roofline-tool-ert/"
  # Upstream has no tags; 1.1.0 is the version in its directory names.
  url "https://bitbucket.org/berkeleylab/cs-roofline-toolkit.git",
      revision: "09663aad764d3c6cefa4d9de1f1213b5f03af9df"
  version "1.1.0"
  license all_of: [
    "BSD-3-Clause-LBNL",
    "GPL-2.0-only" => { with: "Classpath-exception-2.0" },
  ]
  head "https://bitbucket.org/berkeleylab/cs-roofline-toolkit.git", branch: "master"

  depends_on "gcc" # for OpenMP, which Apple's clang lacks
  depends_on "gnuplot"
  depends_on "python@3.14"

  on_macos do
    on_arm do
      depends_on "openjdk"
    end
    on_intel do
      # homebrew/core's `openjdk` needs arm64 on macOS; this tap's builds on Intel.
      depends_on "zbeekman/tap/openjdk"
    end
  end

  on_linux do
    depends_on "patchelf" => :build
    depends_on "at-spi2-core"
    depends_on "cairo"
    depends_on "fontconfig"
    depends_on "freetype"
    depends_on "gdk-pixbuf"
    depends_on "glib"
    depends_on "gtk+3"
    depends_on "libx11"
    depends_on "libxtst"
    depends_on "libxxf86vm"
    depends_on "mesa"
    depends_on "openjdk"
    depends_on "pango"
  end

  # The visualizer needs JavaFX, which `openjdk` lacks and no formula provides.
  resource "javafx" do
    on_macos do
      on_arm do
        url "https://download2.gluonhq.com/openjfx/27.0.1.1/openjfx-27.0.1.1_osx-aarch64_bin-sdk.zip"
        sha256 "6d8305aeb4bbd7266349c7daae683bdc783bf04e07d68d2f674d5280d0729ddc"
      end
      on_intel do
        url "https://download2.gluonhq.com/openjfx/27.0.1.1/openjfx-27.0.1.1_osx-x64_bin-sdk.zip"
        sha256 "50de46e77de71908e0476cf8c04f261f238c2c2128d7949200e2548758e7a4bc"
      end
    end
    on_linux do
      on_arm do
        url "https://download2.gluonhq.com/openjfx/27.0.1.1/openjfx-27.0.1.1_linux-aarch64_bin-sdk.zip"
        sha256 "62a892ba1a49b92285cf827212ef8e94801b953949b4fccf5e8cecf54ca06899"
      end
      on_intel do
        url "https://download2.gluonhq.com/openjfx/27.0.1.1/openjfx-27.0.1.1_linux-x64_bin-sdk.zip"
        sha256 "a5a9c196d9949355d0bee351b56783f33f9508a62dae086f8e92a910aa2aa290"
      end
    end
  end

  def install
    # gnuplot 6 removed `set clabel`, which gnuplot 5 replaced with `set cntrlabel format`.
    inreplace Dir["Empirical_Roofline_Tool-1.1.0/Plot/*.gnu.template"], "set clabel ", "set cntrlabel format "

    # `ert` finds its kernels, drivers and scripts next to itself.
    libexec.install "Empirical_Roofline_Tool-1.1.0" => "ert"
    rewrite_shebang detected_python_shebang, libexec/"ert/ert", *(libexec/"ert/Scripts").glob("*.py")
    bin.write_exec_script libexec/"ert/ert"

    # `gcc` names its compilers by major version, which changes when it is
    # upgraded, so find the current one each time ERT compiles.
    (libexec/"g++").write <<~SH
      #!/bin/bash
      exec "#{formula_opt_bin("gcc")}"/g++-[0-9]* "$@"
    SH
    (libexec/"g++").chmod 0755
    (libexec/"ert/Config/config.homebrew").write <<~EOS
      # Homebrew's GCC with OpenMP, without MPI. Set ERT_PROCS_THREADS and
      # ERT_OPENMP_THREADS to the threads to measure, and add CPU flags such as
      # -march=native to ERT_CFLAGS.

      ERT_RESULTS Results

      ERT_DRIVER  driver1
      ERT_KERNEL  kernel1

      ERT_MPI         False

      ERT_OPENMP         True
      ERT_OPENMP_CFLAGS  -fopenmp
      ERT_OPENMP_LDFLAGS -fopenmp

      ERT_FLOPS   1,2,4,8,16
      ERT_ALIGN   32

      ERT_CC      #{opt_libexec}/g++
      ERT_CFLAGS  -O3

      ERT_LD      #{opt_libexec}/g++
      ERT_LDFLAGS
      ERT_LDLIBS

      ERT_PRECISION FP64

      ERT_RUN  export OMP_NUM_THREADS=ERT_OPENMP_THREADS; ./ERT_CODE

      ERT_PROCS_THREADS  #{Hardware::CPU.cores}
      ERT_OPENMP_THREADS #{Hardware::CPU.cores}

      ERT_NUM_EXPERIMENTS 5

      ERT_MEMORY_MAX 1073741824

      ERT_WORKING_SET_MIN 1

      ERT_TRIALS_MIN 1

      ERT_GNUPLOT #{formula_opt_bin("gnuplot")}/gnuplot
    EOS

    # Only the JavaFX modules the visualizer uses, and their native libraries:
    # the media and web ones link libraries no formula here provides.
    resource("javafx").stage do
      (libexec/"javafx").install Dir["lib/javafx.{base,graphics,controls,swing}.jar"],
                                 Dir["lib/lib{decora,glass,javafx,prism}*"], "legal"
    end
    # JavaFX's prebuilt libraries look for GTK, X11 and GL only in system paths.
    if OS.linux?
      (libexec/"javafx").glob("*.so").each do |so|
        system "patchelf", "--set-rpath", HOMEBREW_PREFIX/"lib", so
      end
    end
    # The jar's own loader can't see JavaFX on the module path, so run its main
    # class from a class path of the jars it bundles.
    libexec.install "Roofline_Visualizer-1.1.0/RooflineChart.jar"
    system "unzip", "-q", libexec/"RooflineChart.jar", "*.jar", "-d", libexec/"lib"
    # Like `write_jar_script`, which only runs a jar's own main class.
    (bin/"rooflineVisualizer").write <<~SH
      #!/bin/bash
      export JAVA_HOME="#{Language::Java.overridable_java_home_env[:JAVA_HOME]}"
      exec "${JAVA_HOME}/bin/java" --module-path "#{opt_libexec}/javafx" \\
        --add-modules javafx.controls,javafx.swing --enable-native-access javafx.graphics \\
        -cp "#{opt_libexec}/RooflineChart.jar:#{opt_libexec}/lib/*" rooflineviewpart.views.RooflineChart "$@"
    SH
  end

  def caveats
    <<~EOS
      Sample ERT configuration files are in:
        #{opt_libexec}/ert/Config
      config.homebrew there uses Homebrew's GCC with OpenMP; copy and edit it.
      The ERT manual is:
        #{opt_libexec}/ert/ERT_Users_Manual.pdf
    EOS
  end

  test do
    cp libexec/"ert/Config/config.homebrew", "config"
    inreplace "config" do |s|
      s.gsub!(/^ERT_FLOPS .*/, "ERT_FLOPS 1")
      s.gsub!(/^ERT_PROCS_THREADS .*/, "ERT_PROCS_THREADS 2")
      s.gsub!(/^ERT_OPENMP_THREADS .*/, "ERT_OPENMP_THREADS 2")
      s.gsub!(/^ERT_NUM_EXPERIMENTS .*/, "ERT_NUM_EXPERIMENTS 1")
      s.gsub!(/^ERT_MEMORY_MAX .*/, "ERT_MEMORY_MAX 1048576")
    end
    system bin/"ert", "config"
    assert_match "\"OPENMP_THREADS 2\"", (testpath/"Results/Run.001/roofline.json").read

    # The visualizer is a GUI, so a Java agent runs `rooflineVisualizer` up to
    # its main method: it checks that every viewer class resolves the types in
    # its signatures, then exits before a window opens.
    (testpath/"Agent.java").write <<~JAVA
      import java.util.jar.JarFile;

      public class Agent {
        public static void premain(String jarPath) throws Exception {
          try (JarFile jar = new JarFile(jarPath)) {
            for (String entry : jar.stream().map(e -> e.getName()).toList()) {
              if (!entry.startsWith("rooflineviewpart/") || !entry.endsWith(".class")) continue;
              String name = entry.replace('/', '.').replaceFirst("\\\\.class$", "");
              Class<?> c = Class.forName(name, false, ClassLoader.getSystemClassLoader());
              c.getDeclaredFields();
              c.getDeclaredMethods();
              c.getDeclaredConstructors();
            }
          }
          System.out.println("ok");
          System.exit(0);
        }
      }
    JAVA
    (testpath/"manifest").write "Premain-Class: Agent\n"
    system formula_opt_bin("openjdk")/"javac", "Agent.java"
    system formula_opt_bin("openjdk")/"jar", "cfm", "agent.jar", "manifest", "Agent.class"
    ENV.delete "JAVA_HOME"
    ENV["JDK_JAVA_OPTIONS"] = "-javaagent:#{testpath}/agent.jar=#{libexec}/RooflineChart.jar"
    assert_equal "ok", shell_output(bin/"rooflineVisualizer").lines.last.chomp
  end
end
