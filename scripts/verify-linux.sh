#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# The Maven build compiles and bundles the native library.
mvn -B clean verify spotless:check

# Amazon Linux 2018.03 and CentOS 7 provide glibc 2.17 and GLIBCXX_3.4.19.
native=target/classes/native/libinotify-java-noglobal.so
required=$(objdump -T "$native" | grep -oE '(GLIBC|GLIBCXX|CXXABI)_[0-9.]+' | sort -u)
echo "Required symbol versions:" $required
for limit in GLIBC_2.17 GLIBCXX_3.4.19 CXXABI_1.3.7; do
    newest=$({ grep "^${limit%%_*}_" <<<"$required" || true; echo "$limit"; } | sort -V | tail -1)
    [[ "$newest" == "$limit" ]] || { echo "$native requires $newest, newer than $limit" >&2; exit 1; }
done

# Exercise extraction/loading from the deliverable JAR without the build .so on java.library.path.
mvn -B org.apache.maven.plugins:maven-dependency-plugin:3.9.0:build-classpath \
    -Dmdep.outputFile=target/test-classpath.txt -Dmdep.includeScope=test
jars=()
for jar in target/uetlib-inotify-java-*.jar; do
    if [[ "$jar" == *-sources.jar || "$jar" == *-javadoc.jar ]]; then
        continue
    fi
    jars+=("$jar")
done
[[ ${#jars[@]} -eq 1 ]] || { echo 'Expected one packaged library JAR' >&2; exit 1; }
java -Xcheck:jni -Dinotify.test.bundled=true -Djava.library.path=/nonexistent \
    -cp "${jars[0]}:target/test-classes:$(cat target/test-classpath.txt)" \
    org.junit.platform.console.ConsoleLauncher execute --fail-if-no-tests \
    --select-class=ch.uetlib.inotify.NativeIntegrationTest \
    --select-class=ch.uetlib.inotify.RegressionTest
