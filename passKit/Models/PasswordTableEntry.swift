//
//  PasswordTableEntry.swift
//  passKit
//
//  Created by Yishi Lin on 2020/2/23.
//  Copyright © 2020 Bob Sun. All rights reserved.
//

import Foundation

public class PasswordTableEntry: NSObject {
    public let passwordEntity: PasswordEntity
    @objc public let title: String
    public let isDir: Bool
    public let isSynced: Bool
    public let categoryText: String
    public let subtitle: String

    /// `title` and `subtitle` override what a row shows, e.g. the site and username instead of name and folder.
    public init(_ entity: PasswordEntity, title: String? = nil, subtitle: String? = nil) {
        self.passwordEntity = entity
        self.title = title ?? entity.name
        self.subtitle = subtitle ?? entity.dirText
        self.isDir = entity.isDir
        self.isSynced = entity.isSynced
        self.categoryText = entity.dirText
    }

    public func matches(_ searchText: String) -> Bool {
        if Self.match(nameWithCategory: passwordEntity.nameWithDir, searchText: searchText) {
            return true
        }
        return title != passwordEntity.name && Self.match(nameWithCategory: "\(title) \(subtitle)", searchText: searchText)
    }

    public static func match(nameWithCategory: String, searchText: String) -> Bool {
        let titleSplit = nameWithCategory.split { !($0.isLetter || $0.isNumber || $0 == ".") }
        for str in titleSplit {
            if str.localizedCaseInsensitiveContains(searchText) {
                return true
            }
            if searchText.localizedCaseInsensitiveContains(str) {
                return true
            }
        }

        return false
    }
}
