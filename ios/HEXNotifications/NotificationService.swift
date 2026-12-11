import UserNotifications

/// Runs for a push with `mutable-content`, even while Jot is closed. A `jotCodeSealed` is opened
/// with this iPhone's key and left in the App Group for the keyboard. The alert is shown exactly
/// as it was sent, which never holds the code.
final class NotificationService: UNNotificationServiceExtension {
    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        JotCodeIntake.receive(request.content.userInfo)
        contentHandler(request.content)
    }
}
