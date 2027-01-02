import Foundation

/// 所有响应均由本地闭包产生，不创建 GitHub 客户端会话。
enum PrivateRemoteTests {
    static func run() async throws {
        let shaA = String(repeating: "a", count: 40)
        let shaB = String(repeating: "b", count: 40)
        var hash = shaA
        var visibility = "private"
        var truncated = false
        var size = 2
        var downloads = 0
        var writes = 0
        var blobStatus = 200
        var writeStatus = 201
        var submittedSHA: String?
        let body = Data("[]".utf8)
        let remote = PrivateRemote(repo: "test/data", token: "mock") { request in
            precondition(request.url?.host == "api.github.com")
            precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer mock")
            switch request.url?.path {
            case "/repos/test/data":
                let info = """
                {"id":123,"full_name":"Test/data","private":true,"visibility":"\(visibility)","default_branch":"main"}
                """
                return (Data(info.utf8), 200)
            case "/repos/test/data/git/trees/main":
                let tree = """
                {"truncated":\(truncated),"tree":[
                  {"type":"blob","mode":"100644","path":"tasks.json","size":\(size),"sha":"\(hash)"},
                  {"type":"blob","mode":"100644","path":"layout.json","size":2,"sha":"\(hash)"},
                  {"type":"blob","mode":"100644","path":"ignored.json","size":400000,"sha":"\(shaB)"}
                ]}
                """
                return (Data(tree.utf8), 200)
            case "/repos/test/data/git/blobs/\(hash)":
                downloads += 1
                let blob = """
                {"sha":"\(hash)","encoding":"base64","content":"\(body.base64EncodedString())\\n","size":2}
                """
                return (Data(blob.utf8), blobStatus)
            case "/repos/test/data/contents/watch-state.json":
                precondition(request.httpMethod == "PUT")
                let payload = try JSONDecoder().decode([String: String].self, from: request.httpBody!)
                precondition(payload["content"] == body.base64EncodedString() && payload["branch"] == "main")
                submittedSHA = payload["sha"]
                writes += 1
                return (Data(), writeStatus)
            default: preconditionFailure("Unexpected request")
            }
        }

        let paths: Set<String> = ["tasks.json", "layout.json", "parcels.json"]
        let first = try await remote.fetch(known: [:], paths: paths, pinnedID: nil)
        precondition(first.repoID == 123 && first.changed == ["tasks.json": body, "layout.json": body])
        precondition(first.hashes == ["tasks.json": shaA, "layout.json": shaA] && downloads == 1)
        let known = ["tasks.json": shaA, "layout.json": shaA, "parcels.json": shaB]
        let same = try await remote.fetch(known: known, paths: paths, pinnedID: 123)
        precondition(same.changed.isEmpty && same.hashes == first.hashes && downloads == 1)
        hash = shaB
        let updated = try await remote.fetch(known: known, paths: paths, pinnedID: 123)
        precondition(updated.hashes["tasks.json"] == shaB && downloads == 2)

        blobStatus = 503
        do {
            _ = try await remote.fetch(known: known, paths: paths, pinnedID: 123)
            preconditionFailure("Incomplete update accepted")
        } catch PrivateRemote.Failure.unavailable {}
        blobStatus = 200
        truncated = true
        do {
            _ = try await remote.fetch(known: known, paths: paths, pinnedID: 123)
            preconditionFailure("Truncated directory accepted")
        } catch PrivateRemote.Failure.invalid {}
        truncated = false
        size = 400000
        do {
            _ = try await remote.fetch(known: known, paths: paths, pinnedID: 123)
            preconditionFailure("Oversized blob requested")
        } catch PrivateRemote.Failure.tooLarge {}
        precondition(downloads == 3)

        visibility = "public"
        do {
            _ = try await remote.fetch(known: [:], paths: paths, pinnedID: nil)
            preconditionFailure("Public repository accepted")
        } catch PrivateRemote.Failure.notPrivate {}
        do {
            try await remote.putState(body, expectedSHA: nil, pinnedID: 123)
            preconditionFailure("Public repository received state")
        } catch PrivateRemote.Failure.notPrivate {}
        visibility = "private"
        do {
            try await remote.putState(body, expectedSHA: nil, pinnedID: 456)
            preconditionFailure("Repository identity changed")
        } catch PrivateRemote.Failure.changed {}
        precondition(writes == 0)
        try await remote.putState(body, expectedSHA: nil, pinnedID: 123)
        precondition(writes == 1 && submittedSHA == nil)
        writeStatus = 200
        try await remote.putState(body, expectedSHA: shaA, pinnedID: 123)
        precondition(writes == 2 && submittedSHA == shaA)
        writeStatus = 409
        do {
            try await remote.putState(body, expectedSHA: shaB, pinnedID: 123)
            preconditionFailure("Write conflict ignored")
        } catch PrivateRemote.Failure.conflict {}
        precondition(writes == 3 && submittedSHA == shaB)
        print("Private repository delta and state conflict checks passed")
    }
}
