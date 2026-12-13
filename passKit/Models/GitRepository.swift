//
//  GitRepository.swift
//  pass
//
//  Created by Mingshen Sun on 1/25/25.
//  Copyright © 2025 Bob Sun. All rights reserved.
//
import ObjectiveGit

public typealias TransferProgressHandler = (UnsafePointer<git_transfer_progress>, UnsafeMutablePointer<ObjCBool>) -> Void
public typealias CheckoutProgressHandler = (String, UInt, UInt) -> Void
public typealias PushProgressHandler = (UInt32, UInt32, Int, UnsafeMutablePointer<ObjCBool>) -> Void
public typealias CloneOptions = [AnyHashable: Any]
public typealias PullOptions = [AnyHashable: Any]
public typealias PushOptions = [String: Any]

public class GitRepository {
    let repository: GTRepository
    var branchName: String = "master"

    public init(with localDir: URL) throws {
        guard FileManager.default.fileExists(atPath: localDir.path) else {
            throw AppError.repositoryNotSet
        }
        try self.repository = GTRepository(url: localDir)
        if let currentBranchName = try? repository.currentBranch().name {
            self.branchName = currentBranchName
        }
    }

    public init(from remoteURL: URL, to workingDir: URL, branchName: String, options: CloneOptions, transferProgressBlock: @escaping TransferProgressHandler, checkoutProgressBlock: @escaping CheckoutProgressHandler) throws {
        self.repository = try GTRepository.clone(
            from: remoteURL,
            toWorkingDirectory: workingDir,
            options: options,
            transferProgressBlock: transferProgressBlock
        )
        self.branchName = branchName
        guard !repository.isHEADUnborn else {
            return
        }
        if (try repository.currentBranch().name) != branchName {
            try checkoutAndChangeBranch(branchName: branchName, progressBlock: checkoutProgressBlock)
        }
    }

    public func checkoutAndChangeBranch(branchName: String, progressBlock: @escaping CheckoutProgressHandler) throws {
        self.branchName = branchName
        if let localBranch = try? repository.lookUpBranch(withName: branchName, type: .local, success: nil) {
            let checkoutOptions = GTCheckoutOptions(strategy: .force, progressBlock: progressBlock)
            try repository.checkoutReference(localBranch.reference, options: checkoutOptions)
            try repository.moveHEAD(to: localBranch.reference)
        } else {
            let remoteBranchName = "origin/\(branchName)"
            let remoteBranch = try repository.lookUpBranch(withName: remoteBranchName, type: .remote, success: nil)
            guard let remoteBranchOid = remoteBranch.oid else {
                throw AppError.repositoryRemoteBranchNotFound(branchName: remoteBranchName)
            }
            let localBranch = try repository.createBranchNamed(branchName, from: remoteBranchOid, message: nil)
            try localBranch.updateTrackingBranch(remoteBranch)
            let checkoutOptions = GTCheckoutOptions(strategy: .force, progressBlock: progressBlock)
            try repository.checkoutReference(localBranch.reference, options: checkoutOptions)
            try repository.moveHEAD(to: localBranch.reference)
        }
    }

    public func pull(
        options: PullOptions,
        transferProgressBlock: @escaping TransferProgressHandler
    ) throws {
        let remote = try GTRemote(name: "origin", in: repository)
        try repository.pull(repository.currentBranch(), from: remote, withOptions: options, progress: transferProgressBlock)
    }

    public func getRecentCommits(count: Int) throws -> [GTCommit] {
        var commits = [GTCommit]()
        let enumerator = try GTEnumerator(repository: repository)
        if let targetOID = try repository.headReference().targetOID {
            try enumerator.pushSHA(targetOID.sha)
        }
        for _ in 0 ..< count {
            if let commit = try? enumerator.nextObject(withSuccess: nil) {
                commits.append(commit)
            }
        }
        return commits
    }

    public func add(path: String) throws {
        try repository.index().addFile(path)
        try repository.index().write()
    }

    public func rm(path: String) throws {
        guard let repoURL = repository.fileURL else {
            throw AppError.repositoryNotSet
        }

        let url = repoURL.appendingPathComponent(path)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        try repository.index().removeFile(path)
        try repository.index().write()
    }

    public func mv(from: String, to: String) throws {
        guard let repoURL = repository.fileURL else {
            throw AppError.repositoryNotSet
        }

        let fromURL = repoURL.appendingPathComponent(from)
        let toURL = repoURL.appendingPathComponent(to)
        try FileManager.default.moveItem(at: fromURL, to: toURL)
        try add(path: to)
        try rm(path: from)
    }

    public func commit(name: String, email: String, message: String) throws -> GTCommit {
        guard let signature = GTSignature(name: name, email: email, time: Date()) else {
            throw AppError.gitCreateSignature
        }
        return try commit(signature: signature, message: message)
    }

    public func commit(signature: GTSignature, message: String) throws -> GTCommit {
        let newTree = try repository.index().writeTree()
        if repository.isHEADUnborn {
            return try repository.createCommit(with: newTree, message: message, author: signature, committer: signature, parents: nil, updatingReferenceNamed: "HEAD")
        }
        let headReference = try repository.headReference()
        let commitEnum = try GTEnumerator(repository: repository)
        try commitEnum.pushSHA(headReference.targetOID!.sha)
        guard let parent = commitEnum.nextObject() as? GTCommit else {
            throw AppError.gitCommit
        }
        return try repository.createCommit(with: newTree, message: message, author: signature, committer: signature, parents: [parent], updatingReferenceNamed: headReference.name)
    }

    public func push(
        options: [String: Any],
        transferProgressBlock: @escaping PushProgressHandler
    ) throws {
        let branch = try repository.currentBranch()
        let remote = try GTRemote(name: "origin", in: repository)
        try repository.push(branch, to: remote, withOptions: options, progress: transferProgressBlock)
    }

    public func getLocalCommits() throws -> [GTCommit] {
        let remoteBranchName = "origin/\(branchName)"
        let remoteBranch = try repository.lookUpBranch(withName: remoteBranchName, type: .remote, success: nil)
        return try repository.localCommitsRelative(toRemoteBranch: remoteBranch)
    }

    /// Read-only dump of everything the local commit count depends on.
    public func diagnosticReport(storeURL: URL, configuredBranch: String) -> String {
        var lines: [String] = []
        func section(_ title: String) {
            lines.append("")
            lines.append("== \(title) ==")
        }
        func short(_ oid: GTOID?) -> String {
            oid.map { String($0.sha.prefix(8)) } ?? "nil"
        }
        let dateFormatter = ISO8601DateFormatter()

        section("Store")
        lines.append("path: \(storeURL.path)")
        let attributes = try? FileManager.default.attributesOfItem(atPath: storeURL.path)
        lines.append("created: \((attributes?[.creationDate] as? Date).map(dateFormatter.string) ?? "?")")
        lines.append("modified: \((attributes?[.modificationDate] as? Date).map(dateFormatter.string) ?? "?")")
        let gitAttributes = try? FileManager.default.attributesOfItem(atPath: storeURL.appendingPathComponent(".git").path)
        lines.append(".git created: \((gitAttributes?[.creationDate] as? Date).map(dateFormatter.string) ?? "?")")

        section("HEAD")
        lines.append("configured branch (Defaults): \(configuredBranch)")
        lines.append("branch used for counting: \(branchName)")
        lines.append("HEAD unborn: \(repository.isHEADUnborn), detached: \(repository.isHEADDetached)")
        do {
            let head = try repository.headReference()
            lines.append("HEAD ref: \(head.name) -> \(short(head.targetOID))")
            if let oid = head.targetOID, let commit = try? repository.lookUpObject(by: oid, objectType: .commit) as? GTCommit {
                lines.append("HEAD commit: \(commit.messageSummary)")
            }
        } catch {
            lines.append("HEAD error: \(error)")
        }
        do {
            lines.append("currentBranch: \(try repository.currentBranch().name ?? "nil")")
        } catch {
            lines.append("currentBranch error: \(error)")
        }

        section("Remotes")
        do {
            for name in try repository.remoteNames() {
                let remote = try? GTRemote(name: name, in: repository)
                lines.append("\(name): \(remote?.urlString ?? "?")")
            }
        } catch {
            lines.append("remotes error: \(error)")
        }

        section("References")
        do {
            for name in try repository.referenceNames().sorted() where name.hasPrefix("refs/heads/") || name.hasPrefix("refs/remotes/") {
                let reference = try? repository.lookUpReference(withName: name)
                lines.append("\(name) \(short(reference?.targetOID))")
            }
        } catch {
            lines.append("references error: \(error)")
        }

        section("Local commits")
        let upstreamName = "origin/\(branchName)"
        lines.append("upstream (hidden): refs/remotes/\(upstreamName), pushed: current branch (GTRepository localCommitsRelativeToRemoteBranch)")
        do {
            let upstream = try repository.lookUpBranch(withName: upstreamName, type: .remote, success: nil)
            lines.append("upstream oid: \(short(upstream.oid))")
            let commits = try getLocalCommits()
            for commit in commits {
                lines.append("\(short(commit.oid)) \(dateFormatter.string(from: commit.commitDate)) \(commit.messageSummary)")
            }
            lines.append("count: \(commits.count)")
        } catch {
            lines.append("error: \(error)")
        }

        section("Reflog HEAD (newest first)")
        if let reflog = ((try? repository.lookUpReference(withName: "HEAD")) ?? (try? repository.headReference()))?.reflog {
            lines.append("entries: \(reflog.entryCount)")
            for index in 0 ..< min(reflog.entryCount, 15) {
                guard let entry = reflog.entry(at: index) else {
                    continue
                }
                let time = entry.committer?.time.map(dateFormatter.string) ?? "?"
                lines.append("\(index): \(short(entry.previousOID)) -> \(short(entry.updatedOID)) \(time) \(entry.message ?? "")")
            }
        } else {
            lines.append("unavailable")
        }
        return lines.joined(separator: "\n")
    }

    public func numberOfCommits() -> Int {
        Int(repository.numberOfCommits(inCurrentBranch: nil))
    }

    public func reset() throws {
        let localCommits = try getLocalCommits()
        if localCommits.isEmpty {
            return
        }
        guard let firstLocalCommit = localCommits.last,
              firstLocalCommit.parents.count == 1,
              let newHead = firstLocalCommit.parents.first else {
            throw AppError.gitReset
        }
        try repository.reset(to: newHead, resetType: .hard)
    }

    public func lastCommitDate(path: String) throws -> Date {
        let blameHunks = try repository.blame(withFile: path, options: nil).hunks
        guard let latestCommitTime = blameHunks.map({ $0.finalSignature?.time?.timeIntervalSince1970 ?? 0 }).max() else {
            return Date(timeIntervalSince1970: 0)
        }
        return Date(timeIntervalSince1970: latestCommitTime)
    }
}
