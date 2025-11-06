buildscript {
    repositories {
        mavenCentral()
        gradlePluginPortal()
    }
    dependencies {
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.0.21")
    }
}

plugins {
    kotlin("jvm") version "2.0.21" apply false
}

apply(plugin = "kotlin")

kotlin {
    jvmToolchain(21)
}

group = "com.example"
version = "1.0-SNAPSHOT"

repositories {
    mavenCentral()
}

dependencies {
    testImplementation(kotlin("test"))
    testImplementation("org.junit.jupiter:junit-jupiter-api:5.10.2")
    testRuntimeOnly("org.junit.jupiter:junit-jupiter-engine:5.10.2")
}

tasks.test {
    useJUnitPlatform()
    testLogging {
        events("passed", "skipped", "failed")
        showStandardStreams = true
    }
}

// Task to make shell scripts executable
tasks.register("makeScriptsExecutable") {
    doLast {
        file("summarise.sh").setExecutable(true)
        file("capture_test_case.sh").setExecutable(true)
        println("Made summarise.sh and capture_test_case.sh executable.")
    }
}
