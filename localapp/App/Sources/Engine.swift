import Foundation

struct Msg {
    var role: String  // "user" | "sys" | "bot"
    var text: String
}

final class Engine {
    static let shared = Engine()
    var sessionId: String?

    let fm = FileManager.default

    var homeURL: URL {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("zhome", isDirectory: true)
    }
    var projectsURL: URL { homeURL.appendingPathComponent("projects", isDirectory: true) }
    var runtimeURL: URL { homeURL.appendingPathComponent("runtime", isDirectory: true) }
    var nodeURL: URL { runtimeURL.appendingPathComponent("node24") }
    var zcodeEntry: URL { runtimeURL.appendingPathComponent("zcode/dist/zcode.cjs") }
    var configURL: URL { homeURL.appendingPathComponent("v2/provider_config.json") }

    var hasKey: Bool {
        guard let d = try? Data(contentsOf: configURL) else { return false }
        return d.count > 10
    }

    // MARK: - bootstrap

    /// Copy runtime from bundle to Documents (writable, executable), verify node.
    /// Returns version string like "v24.9.0" on success, error text otherwise.
    func bootstrap(progress: @escaping (String) -> Void) -> String {
        do {
            try fm.createDirectory(at: projectsURL, withIntermediateDirectories: true)
            try fm.createDirectory(at: homeURL.appendingPathComponent("v2"), withIntermediateDirectories: true)
            let stampURL = homeURL.appendingPathComponent("runtime.stamp")
            let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
            var needCopy = true
            if fm.fileExists(atPath: nodeURL.path),
               let s = try? String(contentsOf: stampURL, encoding: .utf8), s == build {
                needCopy = false
            }
            if needCopy {
                progress("复制运行时（首次约 180MB）…")
                if fm.fileExists(atPath: runtimeURL.path) {
                    try fm.removeItem(at: runtimeURL)
                }
                let src = Bundle.main.bundleURL.appendingPathComponent("runtime", isDirectory: true)
                guard fm.fileExists(atPath: src.path) else { return "bundle 内缺少 runtime" }
                try fm.copyItem(at: src, to: runtimeURL)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: nodeURL.path)
                try build.write(to: stampURL, atomically: true, encoding: .utf8)
                progress("运行时已就绪")
            }
            let (rc, out, _) = runNode(["-v"], timeout: 60)
            let v = out.trimmingCharacters(in: .whitespacesAndNewlines)
            if rc == 0 && v.hasPrefix("v") { return v }
            return "node 启动失败 rc=\(rc): \(v.prefix(300))"
        } catch {
            return "bootstrap 失败: \(error.localizedDescription)"
        }
    }

    // MARK: - chat

    func send(_ text: String, completion: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            var args = [self.zcodeEntry.path, "--prompt", text, "--json", "--locale", "zh-CN"]
            if let sid = self.sessionId {
                args += ["--resume", sid]
            }
            let (rc, out, _) = self.runNode(args, cwd: self.projectsURL, timeout: 900)
            let (reply, sid) = self.parse(out: out, rc: rc)
            if let sid = sid { self.sessionId = sid }
            DispatchQueue.main.async { completion(reply) }
        }
    }

    private func parse(out: String, rc: Int32) -> (String, String?) {
        let t = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if let s = t.firstIndex(of: "{"), let e = t.lastIndex(of: "}"), s < e,
           let data = String(t[s...e]).data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            let sid = obj["sessionId"] as? String
            let resp = obj["response"] as? String
            if let r = resp, !r.isEmpty {
                var info = r
                if let usage = obj["usage"] as? [String: Any] {
                    let tokens = usage["totalTokens"] as? Int ?? 0
                    if tokens > 0 { info += "\n\n— \(tokens) tokens" }
                }
                return (info, sid)
            }
        }
        // fallback: raw tail with noise filtered
        var lines = t.components(separatedBy: "\n")
        lines = lines.filter { !$0.contains("expose") && !$0.contains("ZCode Built-in") }
        var tail = lines.suffix(24).joined(separator: "\n")
        if tail.isEmpty { tail = rc == 0 ? "(空输出)" : "退出码 \(rc)" }
        if tail.count > 1500 { tail = String(tail.suffix(1500)) }
        return (tail, nil)
    }

    // MARK: - config

    func writeConfig(key: String, channel: String) throws {
        let isBig = channel == "bigmodel"
        let base = isBig ? "https://open.bigmodel.cn/api/paas/v4" : "https://api.z.ai/api/paas/v4"
        let pid = isBig ? "bigmodel" : "zai"
        let rule: [String: Any] = [
            "providerId": pid,
            "providerName": isBig ? "BigModel API" : "Z.ai API",
            "config": [
                "group": "standard-personal",
                "access": ["type": "api-key", "apiKey": key],
                "api": ["type": "openai-chat-completions", "baseUrl": base],
                "personalModelIds": ["glm-4.7", "glm-4.6", "glm-4.5-air"],
            ],
        ]
        let cfg: [String: Any] = [
            "schemaVersion": 1,
            "config": [
                "providerConfigRules": ["providerRules": [rule]],
                "modelConfigRules": ["providerModelRules": [], "manualProviderModelRules": []],
                "defaultModelSelection": ["providerId": pid, "modelId": "glm-4.7"],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: cfg, options: [.prettyPrinted])
        try fm.createDirectory(at: configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: configURL, options: [.atomic])
    }

    // MARK: - process

    /// posix_spawn-based runner — Foundation.Process 不存在于 iOS SDK。
    private func runNode(_ args: [String], cwd: URL? = nil, timeout: TimeInterval) -> (Int32, String, String) {
        var argv: [UnsafeMutablePointer<CChar>?] = [strdup(nodeURL.path)]
        for a in args { argv.append(strdup(a)) }
        argv.append(nil)

        var env = ProcessInfo.processInfo.environment
        env["HOME"] = homeURL.path
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        env["TMPDIR"] = NSTemporaryDirectory()
        env["LANG"] = "en_US.UTF-8"
        env["NO_COLOR"] = "1"
        var envp: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") }
        envp.append(nil)

        var outP = [Int32](repeating: 0, count: 2)
        var errP = [Int32](repeating: 0, count: 2)
        guard pipe(&outP) == 0, pipe(&errP) == 0 else {
            return (-1, "", "pipe 失败 errno=\(errno)")
        }

        var actions: posix_spawn_file_actions_t? = nil
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_adddup2(&actions, outP[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, errP[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&actions, outP[0])
        posix_spawn_file_actions_addclose(&actions, outP[1])
        posix_spawn_file_actions_addclose(&actions, errP[0])
        posix_spawn_file_actions_addclose(&actions, errP[1])
        if let cwd = cwd {
            posix_spawn_file_actions_addchdir_np(&actions, cwd.path)
        }
        var attrs: posix_spawnattr_t? = nil
        posix_spawnattr_init(&attrs)

        var pid: pid_t = 0
        let sp = posix_spawn(&pid, argv[0], &actions, &attrs, &argv, &envp)
        posix_spawn_file_actions_destroy(&actions)
        posix_spawnattr_destroy(&attrs)
        argv.forEach { free($0) }
        envp.forEach { free($0) }
        guard sp == 0 else {
            close(outP[0]); close(outP[1]); close(errP[0]); close(errP[1])
            return (-1, "", "posix_spawn 失败 rc=\(sp)")
        }
        close(outP[1])
        close(errP[1])

        var killed = false
        let work = DispatchWorkItem {
            guard !killed else { return }
            killed = true
            kill(pid, SIGTERM)
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
                kill(pid, SIGKILL)
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: work)

        let oh = FileHandle(fileDescriptor: outP[0], closeOnDealloc: true)
        let eh = FileHandle(fileDescriptor: errP[0], closeOnDealloc: true)
        let outData = oh.readDataToEndOfFile()
        let errData = eh.readDataToEndOfFile()

        var st: Int32 = 0
        waitpid(pid, &st, 0)
        work.cancel()
        let code: Int32 = killed ? Int32(-2) : (WIFEXITED(st) ? WEXITSTATUS(st) : Int32(-3))
        let out = String(data: outData, encoding: .utf8) ?? ""
        let err = String(data: errData, encoding: .utf8) ?? ""
        if killed {
            return (code, out, err + "\n[超时被终止]")
        }
        return (code, out, err)
    }
}
