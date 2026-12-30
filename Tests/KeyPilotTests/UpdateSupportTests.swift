import Foundation
import Testing
@testable import KeyPilot

@Suite("Update Checker Support Tests")
struct UpdateSupportTests {
    @Test("SemanticVersion compares numeric components")
    func semanticVersionOrdering() {
        #expect(SemanticVersion("0.0.7")! > SemanticVersion("0.0.6")!)
        #expect(SemanticVersion("0.0.10")! > SemanticVersion("0.0.9")!)
        #expect(SemanticVersion("1.2")! == SemanticVersion("1.2.0")!)
        #expect(SemanticVersion("v0.1.0")! == SemanticVersion("0.1.0")!)
        #expect(SemanticVersion("1.2.3-beta+build")! == SemanticVersion("1.2.3")!)
        #expect(SemanticVersion("abc") == nil)
        #expect(SemanticVersion("1..2") == nil)
        #expect(SemanticVersion("") == nil)
    }

    @Test("SemanticVersion parses the latest release from the Atom feed")
    func atomFeedParsing() {
        let feed = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Release notes from KeyPilot</title>
          <entry>
            <id>tag:github.com,2008:Repository/1/v0.0.6</id>
            <link rel="alternate" type="text/html" href="https://github.com/tanguosheng/KeyPilot/releases/tag/v0.0.6"/>
            <title>KeyPilot v0.0.6</title>
            <content type="html">&lt;h3&gt;修复&lt;/h3&gt;
        &lt;ul&gt;
        &lt;li&gt;修复 &lt;code&gt;FinderService&lt;/code&gt; 问题 &amp;amp; 细节。&lt;/li&gt;
        &lt;/ul&gt;
        &lt;hr&gt;
        &lt;h3&gt;下载说明&lt;/h3&gt;
        &lt;ul&gt;&lt;li&gt;忽略这段说明&lt;/li&gt;&lt;/ul&gt;</content>
          </entry>
          <entry>
            <link rel="alternate" type="text/html" href="https://github.com/tanguosheng/KeyPilot/releases/tag/v0.0.10"/>
            <title>KeyPilot v0.0.10</title>
            <content type="html">&lt;h3&gt;新增&lt;/h3&gt;
        &lt;ul&gt;
        &lt;li&gt;更新日志条目。&lt;/li&gt;
        &lt;/ul&gt;</content>
          </entry>
        </feed>
        """
        let release = UpdateRelease.latest(fromFeedData: Data(feed.utf8))
        #expect(release != nil)
        #expect(release?.version == "0.0.10")
        #expect(release?.tagName == "v0.0.10")
        #expect(release?.notes == "新增\n• 更新日志条目。")
        #expect(release?.pkgFileName == "KeyPilot-0.0.10.pkg")
        #expect(release?.pkgURL?.absoluteString == "https://github.com/tanguosheng/KeyPilot/releases/download/v0.0.10/KeyPilot-0.0.10.pkg")
        #expect(release?.checksumsURL?.absoluteString == "https://github.com/tanguosheng/KeyPilot/releases/download/v0.0.10/SHA256SUMS.txt")
        #expect(release?.releasePageURL?.absoluteString == "https://github.com/tanguosheng/KeyPilot/releases/tag/v0.0.10")
    }

    @Test("HTML release notes convert to compact plain text")
    func htmlConversion() {
        let html = """
        <h3>新增</h3>
        <ul>
        <li>支持 <code>⌘T</code> 与 <strong>&quot;标签页&quot;</strong>。</li>
        <li>A &amp; B</li>
        </ul>
        <hr>
        <h3>下载说明</h3>
        <p>should be dropped</p>
        """
        let text = UpdateHTML.plainText(fromHTML: html)
        #expect(text == "新增\n• 支持 ⌘T 与 \"标签页\"。\n• A & B")
    }

    @Test("Release notes truncation adds an ellipsis")
    func notesTruncation() {
        let long = String(repeating: "a", count: 20)
        #expect(UpdateRelease.summarizedNotes(long, maxLength: 10) == "aaaaaaaaaa…")
        #expect(UpdateRelease.summarizedNotes("short", maxLength: 10) == "short")
    }

    @Test("Checksum parsing picks the matching file hash")
    func checksumParsing() {
        let sums = """
        067edd79ded5888f7842f6c91c6e26108d7448e10c4e3f6cf16645e7c95abac3  KeyPilot-0.0.6.pkg
        6cecfbb15c00fad1861f3d31c411a53c8c0b0b0c2136135ee73c56f19c3cc3dc  KeyPilot-0.0.6.app.zip
        """
        #expect(
            UpdateChecksum.expectedSHA256(forFileName: "KeyPilot-0.0.6.pkg", in: sums)
                == "067edd79ded5888f7842f6c91c6e26108d7448e10c4e3f6cf16645e7c95abac3"
        )
        #expect(UpdateChecksum.expectedSHA256(forFileName: "KeyPilot-0.0.7.pkg", in: sums) == nil)

        let binaryAndPrefixed = """
        not-a-hash  KeyPilot-0.0.7.pkg
        067EDD79DED5888F7842F6C91C6E26108D7448E10C4E3F6CF16645E7C95ABAC3 *./KeyPilot-0.0.7.pkg
        """
        #expect(
            UpdateChecksum.expectedSHA256(forFileName: "KeyPilot-0.0.7.pkg", in: binaryAndPrefixed)
                == "067edd79ded5888f7842f6c91c6e26108d7448e10c4e3f6cf16645e7c95abac3"
        )
    }

    @Test("SHA-256 hashing matches known vector")
    func sha256Hashing() {
        #expect(
            UpdateChecksum.sha256Hex(of: Data("abc".utf8))
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    @Test("Installer preflight and post-install verification handle skipped installs")
    func installVerification() {
        #expect(UpdateInstaller.installBlockedMessage(installedVersion: "0.0.7", targetVersion: "0.0.6") != nil)
        #expect(UpdateInstaller.installBlockedMessage(installedVersion: "0.0.6", targetVersion: "0.0.6") == nil)
        #expect(UpdateInstaller.installBlockedMessage(installedVersion: "0.0.5", targetVersion: "0.0.6") == nil)
        #expect(UpdateInstaller.installBlockedMessage(installedVersion: nil, targetVersion: "0.0.6") == nil)

        #expect(
            UpdateInstaller.verifiedOutcome(.installed, expectedVersion: "0.0.6", installedVersion: "0.0.6")
                == .installed
        )
        #expect(
            UpdateInstaller.verifiedOutcome(.cancelled, expectedVersion: "0.0.6", installedVersion: "0.0.7")
                == .cancelled
        )
        if case .failed(let message) = UpdateInstaller.verifiedOutcome(
            .installed,
            expectedVersion: "0.0.6",
            installedVersion: "0.0.7"
        ) {
            #expect(message.contains("0.0.7"))
        } else {
            Issue.record("Expected failed outcome when installed version differs")
        }
        if case .failed = UpdateInstaller.verifiedOutcome(
            .installed,
            expectedVersion: "0.0.6",
            installedVersion: nil
        ) {
        } else {
            Issue.record("Expected failed outcome when installed version is missing")
        }
    }

    @Test("Install AppleScript quotes paths safely")
    func installerQuoting() {
        #expect(UpdateInstaller.shellSingleQuoted("a'b") == "'a'\\''b'")
        #expect(UpdateInstaller.appleScriptStringLiteral("a\"b\\c") == "\"a\\\"b\\\\c\"")

        let script = UpdateInstaller.appleScript(forPackageAtPath: "/tmp/KeyPilot-0.0.7.pkg")
        #expect(script == "do shell script \"/usr/sbin/installer -pkg '/tmp/KeyPilot-0.0.7.pkg' -target /\" with administrator privileges")
    }
}
