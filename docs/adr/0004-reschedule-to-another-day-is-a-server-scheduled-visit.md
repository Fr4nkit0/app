# A reschedule to another day is a scheduled visit the server places

A driver can reschedule a visit to later today or to another working day within the next 7 days (Monday to Saturday). The two cases work differently. A reschedule for today adds the new stop to today's route on the device, as before. A reschedule to another day can't do that: the server builds each driver's route early in the morning of that day (`routes:generate`), so no future route exists on the device or on the server when the driver reschedules. Instead, the device keeps a scheduled visit (origin stop, day, optional time) and pushes it as `scheduled_visits`. The server stores it next to the visits the admin schedules, and puts it on that day's route when it builds the route.

Decisions agreed with the backend (marilin-web):

- **Whose route it goes to:** the customer's owner driver, even if the driver who rescheduled was covering the customer that day.
- **If the customer already has a stop that day:** that stop is reused and carries the reschedule mark, so no second stop is added.
- **If the stop ends unvisited:** it is flagged for review, the same as a same-day reschedule.
- **Changing or cancelling it:** the driver can't do either from the app. Only the admin can, from the scheduled visits screen.
- **Validation:** the device checks the day (`rescheduleDays`), and the server checks it again. The server rejects with a stable code when the day is out of range, the stop was already rescheduled, or the customer has no driver. A rejected visit stops showing on the origin stop, and the origin stop ends as absent.
- **How the stops show it:** when the day's route is downloaded, the new stop carries `rescheduled_from_date`. It is for display only ("Reprogramada desde el lunes 30/11"): the original stop belongs to a route the device no longer holds. The origin stop shows "Reprogramada para el miércoles 2/12" from the local record.

We rejected creating future routes on the server, because the route generator fills in an existing route and the pull only reads today's.
