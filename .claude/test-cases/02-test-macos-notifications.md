# Test cases for 02: Test macOS notifications

Ticket: [02-test-macos-notifications](../../docs/tickets/02-test-macos-notifications.md)

| ID | Proof | Case | Expected |
|---|---|---|---|
| T02-01 | manual | First start of the test build | macOS asks for permission |
| T02-02 | manual | Notification 10 seconds after the app closes | It shows, or the error is written down |
| T02-03 | manual | Second build with a new signature | The permission stays, or the change is written down |
| T02-04 | manual | Click on the notification | The app opens |
| T02-05 | manual | Clean-up | No temporary code stays in the branch |
