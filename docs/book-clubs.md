# Book clubs

Status: version 1 built, 2026-12-11. It is waiting for the server deploy and
a test on real phones. The first section says what v1 ships and what comes
next. The rest is the original proposal, kept for the reasoning behind it.
Where v1 differs from the proposal, the first section wins.

## What version 1 ships

Decisions taken before building:

- **Free for everyone.** Every signed-in reader can create and join clubs.
  There is no Pro gate. Rate limits guard cost and abuse instead.
- **No friends needed.** A club is shared with an invite link, a QR code or a
  short code. Joining a club never makes people friends.
- **No remote push.** Version 1 uses in-app badges and one local
  notification at most a day.

### Server (Convex)

- Tables `clubs`, `clubMembers` and `clubPosts`. The `reports` table gains
  the reasons `spoiler` and `offTopic`, plus optional `clubId`, `postId` and
  `excerpt` fields.
- `clubs/clubs.ts`: list your clubs, preview an invite, create, join, leave,
  rename, change the book, make a new invite link, roles, hand over
  ownership, remove a member, delete a club, progress and hiding it.
- `clubs/posts.ts`: the club page (spoiler-filtered), post, reply, delete or
  remove a post, mark read, report.
- `clubs/http.ts`: the invite web page at `/v1/club/<code>`. It shows the club
  name, its book and member count, with buttons to open the app or get it.
- Non-members get `not_found` for every club call, so club ids leak nothing.
- Deleting an account leaves every club (ownership passes on) and deletes
  that person's posts. Deleted clubs are purged in the background, and the
  hourly sweep picks up any purge that stalled.

### Spoiler safety

Filtering happens on the server. A post's text never reaches a phone whose
reader hasn't got there.

- Every post stores a position: a percentage of the book with one decimal,
  plus the chapter number when the app knows it.
- A reply's position is the further of the writer's place and the parent
  post's place. So a reply never gives away more than its thread.
- You see posts up to your place plus a margin of 0.5%. Once you finish the
  book, you see everything. Your own posts always show.
- Posts further ahead come back only as counts per chapter number ("2 posts
  further ahead, Chapter 9"). No text, no author and no chapter title.
- "Show anyway" asks for confirmation. Then the app asks the server for posts
  up to that place. The choice lasts until the app restarts.
- Posts from people you blocked, or who blocked you, are hidden both ways.
- When the club changes its book, old posts stay with the old book and never
  show for the new one.

### App

- The Friends tab has a **Book clubs** section. It lists your clubs with
  unread counts and offers "Start a club" and "Join with a code".
- **Creating:** a name, plus a book from your library. The book you opened
  last is picked for you. Only the title, author, language and, for bundled
  or free classics, its source are shared.
- **Members without the book:** the club card offers the quickest way in.
  Bundled starter books are added in one tap. Free classics from Project
  Gutenberg or Wikisource download straight away. For any other book it can
  search Free classics, or the member links a copy they already have.
- **Club page:** the book, everyone's place on one progress bar, and the
  discussion grouped by place in the book with covers for what's ahead. There
  is a composer that pins each post to your current place.
- **Reader:** the reader menu shows "Discuss in (club)" when one of your
  clubs reads this book. It opens the composer pinned to the page you're on.
- **Invites:** a sheet with a QR code, the copyable code and a share button.
  `kachaow://club/<code>` links and the web page both open a join preview.
- **Settings:** rename, change the book, new invite link, roles, hand over,
  remove members, report, leave, delete. You can also hide your progress, turn
  reminders off and pick which copy in your library is the club book.
- **Progress** is sent when you close the book in the reader and when a club
  page opens. It is the furthest place you reached, sent at most once a minute.
- **Nudges:** when the app goes to the background with unread posts, it
  schedules one local notification two hours later, at most once every 20
  hours: "Your club posted about chapters you've read." Opening the app cancels it.

### Limits

| Limit | Value |
|---|---|
| Members per club | 30 |
| Clubs per person | 10 |
| Moderators per club | 3 |
| New clubs | 3 a day |
| Joins | 20 a day, per account and per device |
| Posts | 30 an hour per club, 200 a day |
| Management actions | 60 a day |
| New invite links | 3 an hour, 10 a day |
| Invite page views | 60 an hour per IP |
| Post length | 1,000 characters |
| Club name | 40 characters |
| Reports | 20 a day (shared with friends) |

### What's next

- **Remote push** (APNs and FCM, device tokens, a sender on the server). The
  rule stays the same: a notification never quotes a post that is ahead.
- A finish date with a reminder three days before.
- Quoting a passage from the reader into a post, and reactions.
- Join approval for owners who want it, and pinned posts.
- A badge on the Friends tab for unread club posts.
- Universal links (`https://…/club/<code>` opening the app directly).

## What a club is

A club is a small private group that reads one book together. It has members,
a current book with an optional finish date, and a discussion where every post
is tied to a place in the book. Nobody sees a post about a place they haven't
reached yet.

Clubs are for friends, families, classrooms and office groups. They are not
public communities. There is no club directory, no club search and no stranger
joining from a feed. That keeps the moderation load small and the privacy
story simple.

Limits for 1.x:

- **Size:** up to 30 members (owner included).
- **Clubs per person:** up to 10.
- **Current book:** one per club. Past books are kept as a list of titles.

## Creating and joining without friends first

You don't need friends in the app to start a club. Creating one works the same
way as the friend invite that exists today:

1. **Create:** the owner picks the club's name, an optional emoji and the
   current book. The book comes from their library, Free classics or a search
   of the title only.
2. **Invite:** every club gets its own random `inviteCode`. Account → Invite
   already has the link, the QR code and the share sheet (`invite_share.dart`).
   Clubs reuse those widgets with a club link
   (`https://walhallaa.com/c/<code>`).
3. **Join:** opening the link either opens the app on a "Join this club?"
   card or goes to the store first. The card shows the club name, the book,
   the member count and who invited you. You need a social account, which
   means the same age gate (16+) and username setup as friends. Joining never
   makes you friends with the other members.
4. **Approval (optional):** the owner can switch on "Approve new members".
   New members then wait in a request list. It's off by default because the
   link itself is the secret.
5. **Reset:** the owner can reset the link at any time. Old links stop
   working, and members who already joined stay.

Owners can also invite their existing friends straight from their friends
list, with no link needed.

## Members and the shared book

- **Roles:** owner (one), moderators (up to 3, chosen by the owner) and
  members.
- **Owner and moderators** can change the book, set the finish date, pin a
  post, remove posts and remove members. Only the owner can delete the club
  or hand over ownership.
- **Leaving:** anyone can leave. If the owner leaves, ownership goes to the
  oldest moderator, or else to the oldest member.
- **Getting the book:** the club stores the book's title, author, language
  and, when known, its source: a Gutenberg number, a Vikikaynak page or an
  ISBN. The app then offers "Get this book", which uses Free classics for
  public-domain titles and a store search for everything else. We never send
  book files between members.
- **Matching:** the club matches a member's own copy by title and author,
  with fuzzy matching. The member can also link a library book by hand ("This
  is the club book"). Editions differ, so positions are percentages (see
  below).

## Spoiler-safe discussion

Every post stores where the writer was in the book when they wrote it:

- `positionPct`: 0–100 with one decimal place. This is the main key because
  it survives different editions.
- `chapterIndex` and `chapterTitle`: used when the writer's copy has chapters.
  They're shown as context ("Chapter 7").

Each member's own reading position (`progressPct`) is synced to the club
while they read. It updates at most once a minute, plus once when they close
the book.

What a member sees:

- **Posts at or before their position:** shown normally.
- **Posts ahead of their position:** collapsed into one line, "3 posts further
  ahead (Chapter 9)". They can still tap "Show anyway", which asks for
  confirmation once per post.
- **Replies:** carry the position of the post they reply to or the replier's
  own, whichever is later. That stops a reply from leaking what happens later.
- **Margin of error:** a small 0.5% so different editions don't hide a post
  that is really on the same page.
- **Finished books:** once a member finishes, nothing is hidden for them.

The server never sends a hidden post's text to a member who isn't there yet.
It sends only the count and the chapter label. The filter runs in the Convex
query, not in the app, so an old build or a modified client cannot leak
spoilers.

Posts are plain text up to 1,000 characters, with an optional quote from the
book of up to 280 characters. There are no images or links in 1.x, which
removes most of the abuse surface. Reactions are a fixed set of five emoji.

Ask (the in-app book assistant) could later answer "What did the club say
about this chapter?". That has to use the same position filter and is out of
scope here.

## Progress and notifications

- **Club page:** shows the book, the finish date, and every member's progress
  as a row of small avatars on a single bar. Members can hide their own
  progress, and then they show as "Reading" with no percentage.
- **Nudges:** the app has no remote push today, only
  `flutter_local_notifications`. So version one works without push:
  - When the app opens, it fetches club updates and shows a badge on the club.
  - A local notification fires once a day at most, if there are new posts you
    can safely read. The text: "Your club posted about chapters you've read."
  - The finish date reminder is a local notification scheduled on the device
    three days before.
- **Real push (later):** this needs APNs and FCM on the server. It's worth
  adding once clubs prove popular. The rule stays the same: a notification
  never quotes a post that is ahead of you.
- **No streak pressure:** we don't send "X is ahead of you" messages. Club
  progress stays calm, in line with the rest of the app.

## Moderation and abuse limits

Clubs reuse the safety rules of the friends feature:

- **Blocks:** if you've blocked someone, you can still join their club. You
  don't see their posts and they don't see yours. The club shows "Posts from
  people you blocked are hidden."
- **Reports:** you can report a post or a whole club. Reports go into the
  existing `reports` table, which gets new reasons and a reference to the
  post or club. The admin flow stays the same.
- **Removals:** owners and moderators can remove a post. The writer sees
  "Removed by a moderator", and the text is deleted from the server, not just
  hidden. Removed members cannot rejoin with the same link until it is reset.
- **Rate limits:** these use the existing `rateLimits` table.
  - Posts: 30 per hour per person per club, and 200 per day in total.
  - Reactions: 300 per hour.
  - Club creation: 3 per day per person.
  - Joins: 20 per day per person.
  - Invite link opens: 60 per hour per IP.
- **Text checks:** the server runs the same checks used for display names and
  usernames (length, control characters and the slur list). Anything more is
  future work, possibly a cheap text classifier.
- **Age:** members must have passed the 16+ gate. Classroom use with younger
  students would need a separate teacher-managed product, and that's out of
  scope.
- **Account deletion:** deleting an account deletes all of that person's
  posts and memberships. Ownership is handed over as described above.
- **Retention:** posts are kept for as long as the club exists. Deleting the
  club deletes everything within 24 hours (soft delete first, then a cron
  job).

## Data model (Convex)

```ts
clubs: defineTable({
  name: v.string(),                 // 1–40 chars
  emoji: v.optional(v.string()),
  ownerId: v.id('users'),
  inviteCode: v.string(),           // random, resettable
  approveJoins: v.boolean(),
  book: v.optional(v.object({
    title: v.string(),
    author: v.string(),
    language: v.optional(v.string()),
    source: v.optional(v.string()), // 'gutenberg:46' | 'vikikaynak:Kaşağı' | 'isbn:…'
    startedAt: v.number(),
    finishBy: v.optional(v.number()),
  })),
  pastBooks: v.array(v.object({ title: v.string(), author: v.string(), endedAt: v.number() })),
  memberCount: v.number(),
  createdAt: v.number(),
  deletedAt: v.optional(v.number()),
})
  .index('by_inviteCode', ['inviteCode'])
  .index('by_ownerId', ['ownerId'])
  .index('by_deletedAt', ['deletedAt']),

clubMembers: defineTable({
  clubId: v.id('clubs'),
  userId: v.id('users'),
  role: v.union(v.literal('owner'), v.literal('moderator'), v.literal('member')),
  status: v.union(v.literal('active'), v.literal('pending'), v.literal('removed')),
  progressPct: v.optional(v.number()),   // 0–100, this club's current book
  progressHidden: v.boolean(),
  progressAt: v.optional(v.number()),
  finishedAt: v.optional(v.number()),
  lastReadPostAt: v.optional(v.number()), // for the unread badge
  joinedAt: v.number(),
})
  .index('by_club_status', ['clubId', 'status'])
  .index('by_user_status', ['userId', 'status'])
  .index('by_club_user', ['clubId', 'userId']),

clubPosts: defineTable({
  clubId: v.id('clubs'),
  authorId: v.optional(v.id('users')),   // unset after account deletion
  bookKey: v.string(),                   // which club book the post belongs to
  parentId: v.optional(v.id('clubPosts')),
  body: v.string(),                      // ≤ 1,000 chars
  quote: v.optional(v.string()),         // ≤ 280 chars from the book
  positionPct: v.number(),               // spoiler key (max of own and parent)
  chapterIndex: v.optional(v.number()),
  chapterTitle: v.optional(v.string()),
  pinned: v.optional(v.boolean()),
  removedAt: v.optional(v.number()),
  createdAt: v.number(),
})
  .index('by_club_book_position', ['clubId', 'bookKey', 'positionPct'])
  .index('by_club_createdAt', ['clubId', 'createdAt'])
  .index('by_parent', ['parentId']),

clubReactions: defineTable({
  postId: v.id('clubPosts'),
  userId: v.id('users'),
  emoji: v.string(),                     // one of five
})
  .index('by_post', ['postId'])
  .index('by_post_user', ['postId', 'userId']),
```

There are also two small extensions to tables that already exist:

- `reports` gets an optional `clubId` and `postId`, plus the reasons
  `spoiler` and `offTopic`.
- `rateLimits` gets new bucket names. Its schema doesn't change.

**Queries and mutations:**

- **`clubs.mine`:** lists your clubs with their unread counts.
- **`clubs.page(clubId)`:** returns the club, its members' progress and the
  posts up to your position. Posts further ahead come back only as counts per
  chapter. Blocked authors are filtered out.
- **`clubs.create`, `join(code)`, `leave`, `resetInvite`, `setBook`,
  `setRole`, `removeMember`:** the club and membership actions.
- **`posts.create` and `posts.remove`:** create a post (rate-limited) or
  remove one (by the writer or a moderator).
- **`progress.beat(clubId, pct)`:** syncs reading progress. It is throttled
  on the client and clamped on the server.
- **Join page:** an HTTP route at `/c/<code>` serves the landing page with
  Universal Links and App Links, like the friend invite.

**Sizes:** a 30-person club posting 50 times a day comes to about 1,500 rows
a month. That's trivial for Convex. The spoiler filter is a single index
range on `by_club_book_position`, so it stays cheap as a club grows.

## Effort

The estimates are for one developer who already knows the codebase.

| Piece | Estimate |
|---|---|
| Convex schema, queries, mutations, limits, tests | 4–5 days |
| Invite link and QR, join card, deep links (reusing invite_share) | 2 days |
| Club list, club page, member list, roles | 4 days |
| Posts: composer with position stamp, collapsed "ahead" list, replies, reactions | 4–5 days |
| Reader hook: progress beat, "Discuss this page" entry from the reader | 2 days |
| Moderation: report, remove, block handling, deletion cascade | 2 days |
| Local notifications, unread badges | 1–2 days |
| EN/TR copy, accessibility, polish | 2 days |
| **Total** | **about 4–5 weeks** |

Remote push (APNs and FCM, tokens, a server sender) adds another week.

## Open questions

- Should clubs be free, or a Pro feature? A suggestion: anyone can join a club
  for free, and only Pro members can create clubs beyond the first one. Free
  joining matters because invites are how clubs grow.
- Should a club's book be one we can provide (Free classics)? That would make
  "Get this book" seamless for everyone. Otherwise every member needs their
  own copy.
- Should clubs launch before remote push exists? Without it, clubs feel quiet.
  An in-app badge plus one daily local nudge is probably enough for a first
  version.
