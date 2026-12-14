//
//  DownloadInterruptReason.swift
//  Luna
//
//  Why a download stopped, read off the error WebKit, Foundation or the
//  filesystem handed back, so the row can say it in one line. The groups are
//  Chromium's interrupt reasons, folded to the five a person can act on.
//

import Foundation

enum DownloadInterruptReason: Equatable {
    /// The disk is full, the folder refused the write, or the file could not
    /// be moved into place.
    case file
    case network
    /// The server answered with an error status, or with nothing usable (nil).
    case server(Int?)
    case user
    /// Luna was not there to stop it: a crash or a forced quit.
    case crash

    /// The error's own domain decides. One the table does not place defers to
    /// the error it wraps, because a full disk reaches the download wrapped in
    /// whatever the network layer was doing at the time.
    init(error: any Error) {
        let error = error as NSError
        if let placed = Self.place(error) {
            self = placed
        } else if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            self.init(error: underlying)
        } else {
            self = .network
        }
    }

    /// An HTTP status that means the body is not the file.
    init?(status: Int) {
        guard status >= 400 else { return nil }
        self = .server(status)
    }

    private static func place(_ error: NSError) -> Self? {
        switch error.domain {
        case NSURLErrorDomain:
            return placeURL(error.code)
        case NSCocoaErrorDomain:
            if error.code == NSUserCancelledError { return .user }
            return (NSFileErrorMinimum ... NSFileErrorMaximum).contains(error.code) ? .file : nil
        case NSPOSIXErrorDomain:
            switch Int32(error.code) {
            case ENOSPC, EDQUOT, EACCES, EPERM, EROFS, EFBIG, ENAMETOOLONG, ENOENT, EIO: return .file
            default: return .network
            }
        default:
            return nil
        }
    }

    private static func placeURL(_ code: Int) -> Self? {
        switch code {
        case NSURLErrorCancelled, NSURLErrorUserCancelledAuthentication:
            .user
        case NSURLErrorCannotCreateFile, NSURLErrorCannotOpenFile, NSURLErrorCannotCloseFile,
             NSURLErrorCannotWriteToFile, NSURLErrorCannotRemoveFile, NSURLErrorCannotMoveFile:
            .file
        case NSURLErrorBadServerResponse, NSURLErrorZeroByteResource, NSURLErrorCannotParseResponse,
             NSURLErrorCannotDecodeRawData, NSURLErrorCannotDecodeContentData, NSURLErrorResourceUnavailable,
             NSURLErrorHTTPTooManyRedirects, NSURLErrorRedirectToNonExistentLocation:
            .server(nil)
        case NSURLErrorUnknown:
            nil
        default:
            .network
        }
    }

    /// The row's second line.
    var line: String {
        switch self {
        case .file: String(localized: "Couldn’t save the file")
        case .network: String(localized: "Connection lost")
        case let .server(status?): String(localized: "Server didn’t send the file (\(status))")
        case .server(nil): String(localized: "Server didn’t send the file")
        case .user: String(localized: "Cancelled")
        case .crash: String(localized: "Stopped when Luna closed")
        }
    }
}

/// The form kept in `DownloadRecord.reason`.
extension DownloadInterruptReason: RawRepresentable {

    init?(rawValue: String) {
        switch rawValue {
        case "file": self = .file
        case "network": self = .network
        case "server": self = .server(nil)
        case "user": self = .user
        case "crash": self = .crash
        default:
            guard rawValue.hasPrefix("server:"), let status = Int(rawValue.dropFirst("server:".count)) else { return nil }
            self = .server(status)
        }
    }

    var rawValue: String {
        switch self {
        case .file: "file"
        case .network: "network"
        case let .server(status?): "server:\(status)"
        case .server(nil): "server"
        case .user: "user"
        case .crash: "crash"
        }
    }

    /// What a stored row says. Rows written before reasons were kept hold a
    /// sentence instead, and every one of those was a download Luna was not
    /// there to stop.
    init(stored: String?) {
        self = stored.flatMap(Self.init(rawValue:)) ?? .crash
    }
}
