plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.detekt)
}

android {
    namespace = "com.etducky.lamplight"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.etducky.lamplight"
        minSdk = 26
        targetSdk = 36
        // Stores refuse an upload whose number is not higher than the last, so store builds count up by themselves.
        versionCode = System.getenv("VERSION_CODE")?.toIntOrNull() ?: 1
        versionName = "1.1"
        // A store build is signed with the store key. Every other build is the full one: it has
        // playlists, opening at power-on, kiosk mode and the Apps section, and carries a package
        // name of its own so that neither store will take it as an update to the listed app.
        val full = System.getenv("STORE_KEYSTORE").isNullOrEmpty()
        // Live TV playlists are in the full build, and in a store build only when it is asked for.
        // The store workflow asks for them in the Google Play bundle and not in the Amazon APK.
        val playlists = full || System.getenv("STORE_PLAYLISTS") == "true"
        buildConfigField("boolean", "IPTV", playlists.toString())
        // Opening at power-on, kiosk mode and the Apps section. Their manifest entries are in src/full.
        buildConfigField("boolean", "KIOSK", full.toString())
        resValue("string", "app_name", if (full) "Lamplight With IPTV" else "Lamplight")
        manifestPlaceholders["playlists"] = if (playlists) "included" else "left-out"
        if (full) {
            applicationIdSuffix = ".full"
            versionNameSuffix = "-github"
        }
    }

    // Test builds are signed with the key in the repository so each build can be installed over the
    // last one. It is public and only suitable for testing. Store builds are signed with a private
    // key that is handed to the build through the environment and never stored in the repository.
    val storeKey = System.getenv("STORE_KEYSTORE")?.takeIf { it.isNotEmpty() }
    signingConfigs {
        if (storeKey != null) {
            create("store") {
                storeFile = file(storeKey)
                storePassword = System.getenv("STORE_PASSWORD")
                keyAlias = System.getenv("STORE_KEY_ALIAS")
                keyPassword = System.getenv("STORE_KEY_PASSWORD") ?: System.getenv("STORE_PASSWORD")
            }
        }
        getByName("debug") {
            storeFile = rootProject.file("debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    // The release build is what gets installed. A debug build of a Compose app runs several times
    // slower, which shows as laggy focus and scrolling on a Chromecast.
    if (System.getenv("STORE_KEYSTORE").isNullOrEmpty()) {
        listOf("debug", "release").forEach { sourceSets.getByName(it).manifest.srcFile("src/full/AndroidManifest.xml") }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName(if (storeKey != null) "store" else "debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
        freeCompilerArgs += "-opt-in=androidx.tv.material3.ExperimentalTvMaterial3Api"
        // The compiler's own null checks cannot fail from Kotlin callers, so a mutation run leaves them out.
        if (gradle.startParameter.taskNames.any { "mutationTest" in it }) {
            freeCompilerArgs += listOf("-Xno-param-assertions", "-Xno-call-assertions", "-Xno-receiver-assertions")
        }
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
}

detekt {
    buildUponDefaultConfig = false
    config.setFrom(rootProject.file("config/detekt.yml"))
}

// The software sound decoder is built by tools/sound-decoder/build.sh, which the build workflows run.
// Without the file the app still builds, and leaves those sound formats to the device and the server.
val soundDecoder = file("libs/sound-decoder.aar")

dependencies {
    if (soundDecoder.exists()) implementation(files(soundDecoder))
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.foundation)
    implementation(libs.compose.material3)
    implementation(libs.tv.material)
    implementation(libs.activity.compose)
    implementation(libs.lifecycle.runtime.compose)
    implementation(libs.navigation.compose)
    implementation(libs.media3.exoplayer)
    implementation(libs.media3.exoplayer.hls)
    implementation(libs.media3.ui)
    implementation(libs.ktor.client.core)
    implementation(libs.ktor.client.okhttp)
    implementation(libs.ktor.client.content.negotiation)
    implementation(libs.ktor.serialization.json)
    implementation(libs.serialization.json)
    implementation(libs.coil.compose)
    implementation(libs.coil.network.okhttp)
    implementation(libs.zxing.core)

    testImplementation(libs.junit)
    testImplementation(libs.ktor.client.mock)
}

// Mutation testing: PIT changes the logic one small piece at a time and checks that a test notices.
// It covers the app's own logic in the data package. Classes that only talk to a network or to
// Android are left out, because unit tests cannot reach them.
val pitest: Configuration by configurations.creating

dependencies {
    pitest("org.pitest:pitest-command-line:1.17.0")
}

val mutationTargets = listOf("com.etducky.lamplight.data.*")
val mutationExcludedClasses = listOf(
    "com.etducky.lamplight.data.EmbyServer*",
    "com.etducky.lamplight.data.PlexServer*",
    "com.etducky.lamplight.data.SeerrClient*",
    "com.etducky.lamplight.data.Session*",
    "com.etducky.lamplight.data.PhoneLink*",
    "com.etducky.lamplight.data.PlaylistClient*",
    "com.etducky.lamplight.data.*\$\$serializer",
    "com.etducky.lamplight.data.*\$Companion",
    "com.etducky.lamplight.data.PlaylistFetchKt",
)

tasks.register<JavaExec>("mutationTest") {
    group = "verification"
    description = "Runs PIT mutation tests on the app's logic. MUTATION_THRESHOLD sets the score the build must reach."
    dependsOn("compileDebugUnitTestKotlin", "compileDebugJavaWithJavac")
    mainClass.set("org.pitest.mutationtest.commandline.MutationCoverageReport")
    classpath = pitest
    val mainClasses = layout.buildDirectory.dir("tmp/kotlin-classes/debug")
    val testClasses = layout.buildDirectory.dir("tmp/kotlin-classes/debugUnitTest")
    val javaClasses = layout.buildDirectory.dir("intermediates/javac/debug/compileDebugJavaWithJavac/classes")
    val libraries = configurations["debugUnitTestRuntimeClasspath"].incoming.artifactView {
        attributes { attribute(Attribute.of("artifactType", String::class.java), "android-classes-jar") }
    }.files
    val report = layout.buildDirectory.dir("reports/pitest")
    argumentProviders.add(
        CommandLineArgumentProvider {
            val code = listOf(mainClasses.get().asFile, testClasses.get().asFile, javaClasses.get().asFile) +
                libraries.files + android.bootClasspath
            listOf(
                "--reportDir", report.get().asFile.path,
                "--targetClasses", mutationTargets.joinToString(","),
                "--excludedClasses", mutationExcludedClasses.joinToString(","),
                "--targetTests", "com.etducky.lamplight.*",
                "--sourceDirs", file("src/main/kotlin").path,
                "--mutableCodePaths", mainClasses.get().asFile.path,
                "--classPath", code.joinToString(",") { it.path },
                "--outputFormats", "HTML,XML",
                "--timestampedReports", "false",
                "--threads", "2",
                "--mutationThreshold", (System.getenv("MUTATION_THRESHOLD") ?: "0"),
            )
        },
    )
}
