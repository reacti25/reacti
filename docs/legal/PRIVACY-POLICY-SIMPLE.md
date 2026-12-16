# Reacti privacy policy, one page, simple English

The text itself is in
[`backend/database/content/privacy-policy-2026-12.md`](../../backend/database/content/privacy-policy-2026-12.md).
This page keeps the notes about it.

**Status: text approved by Achia on 2026-12-16, not published in production.**
Not legal advice. Achia decided that it goes out without a lawyer.

It replaces the text published on 2026-10-15 (`PRIVACY-POLICY-DRAFT.md`). What
is new: simple words, the camera explained (Achia, 2026-12-09), sharing
explained (the Watch together plan, 2026-12-10), one-time media, last seen,
the invite check, who can see what, and finding the face in a reaction
(2026-12-16).

How it goes live (staging first, golden rule 5):

1. A server migration (`2026_12_16_000000_publish_privacy_policy_2026_12`) puts
   the text on the page. Merging into develop puts it on the **staging** page,
   where Achia reads it.
2. Only after Achia's second yes, the production server deploy puts it on the
   real page. That deploy also brings the hourly clean-up of one-time media
   that section 8 promises.

A later change of words: the admin page (`/admin/dynamic-page`), or a new file
with a new migration.

To confirm before publishing:

- [ ] The Amazon line in section 7 stays for now. It is not about our own
      servers (all on Hostinger; our move to Amazon has not happened). It is
      the first developers' server (`climbiq-goonclimbers.com`, hosted at
      Amazon in the United States), which app versions before 1.8.1 still
      listen to for live messages. Delete the line once production stops
      sending there (`BROADCAST_FANOUT` without `reverb_legacy`). When our own
      move to Amazon happens, section 7 is updated again.
- [x] Contact email: `reacti.ai25@gmail.com` is the right one (Achia,
      2026-12-10).
- [ ] The web page footer shows `support@reacti-app.com`
      (`backend/resources/views/privacy-policy.blade.php`). Achia said to leave
      it, in case it was meant as the support address. Checked 2026-12-10: the
      domain `reacti-app.com` does not exist, so mail to it cannot arrive.
      Proposed: show `reacti.ai25@gmail.com` there too. Waits for Achia's yes.
- [ ] Watch together and the shared clip are turned on for everyone only after
      this text is live (plan decision 6).
- [x] Section 3 does not say that we can reach what is on our servers (removed
      by Achia, 2026-12-16). So it must not say "nobody else" either: that
      would be untrue.
- [ ] Section 8, one-time media: the 24 hours and 14 days depend on the hourly
      clean-up (`chat:prune-one-time`) running on the production server.
      Confirm that before publishing there.
