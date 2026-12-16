# Reacti privacy policy, one page, simple English

**Status: NOT published. For Achia to read first.** Not legal advice. Achia
decided on 2026-12-16 that it goes out without a lawyer.

It replaces the text published on 2026-10-15 (`PRIVACY-POLICY-DRAFT.md`). What
is new: simple words, the camera explained (Achia, 2026-12-09), sharing
explained (the Watch together plan, 2026-12-10), one-time media, last seen,
the invite check, who can see what, and finding the face in a reaction
(2026-12-16).

How it goes live (staging first, golden rule 5):

1. Paste the text under "Privacy Policy" into the `privacy-policy` page in the
   **staging** admin (`/admin/dynamic-page`). Achia reads it in the staging app
   and on the staging web page.
2. Only after Achia's second yes: the same paste in the production admin.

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
- [ ] Section 3, "The people who run Reacti": Achia confirms it is true, and
      that nobody else has access to the servers.
- [ ] Section 8, one-time media: the 24 hours and 14 days depend on the hourly
      clean-up (`chat:prune-one-time`) running on the production server.
      Confirm that before publishing there.

---

# Privacy Policy

**Last updated:** [date of publishing]

Reacti is a messaging app. When you open a photo or video from a friend, Reacti
films your reaction and sends it back to them. This page says what we keep, why
we keep it, and what you can do about it.

**Who runs Reacti:** Achia Rosin, Israel.
**Contact:** reacti.ai25@gmail.com

## 1. The short version

- The camera films only while you open a sealed photo or video. Never at any
  other time.
- Your reaction goes to the friend who sent the photo or video. In a group,
  the people in the group can see it too.
- People in a chat can share what was sent and filmed there, also outside
  Reacti.
- You can delete your messages, your reactions and your account.
- We do not sell your information and we do not show ads.

## 2. How the camera works

- **When it films.** When you open a sealed photo or video a friend sent you,
  the front camera films your face, with sound, while you look at it. That
  short video (5 to 20 seconds) is your reaction.
- **Who sees it.** The friend who sent the photo or video. In a group, the
  sender sees it, and other members see it after they have opened the same
  photo or video themselves.
- **Your permission.** Reacti asks for the camera and the microphone before
  your first sealed photo. Without them, sealed photos and videos stay closed
  and nothing is filmed. You can change this at any time in your phone
  settings.
- **Finding the face.** Reacti may look for where the face is in a reaction, to
  keep it in the middle of the picture. This happens only on the phone. It does
  not recognize who the person is, and nothing about the face is sent to us or
  to anyone else.
- **Deleting a reaction.** Press and hold your reaction in the chat and tap
  Delete for everyone. It leaves the chat and our servers.
- **What deleting cannot do.** Your friend may already have watched, saved or
  shared your reaction. Deleting cannot take that back.

## 3. Who can see what

- **The people in the chat** see what is sent there: the messages, photos,
  videos and reactions.
- **People outside the chat** see it only if someone in the chat shares it with
  them (see the next section).
- **The people who run Reacti.** Messages are not end-to-end encrypted, so we
  are technically able to see what is on our servers. We look only when we have
  to: to check a report, to fix a problem, or when the law requires it.
- **The companies that help us** (section 7) handle only what they need for
  their part.
- **People who work with us on Reacti** may see totals, such as how many
  reactions were sent in a week. Totals do not show who you are or what you
  sent.
- **Nobody else.** We do not sell or give your information to advertisers.

## 4. Sharing and Watch together

Reacti works like other messaging apps: what you send to a chat belongs to the
people in that chat too.

- Anyone in a chat can forward, save or share the photos, videos and reactions
  in it. Reacti does not ask the other person first and does not tell them.
- **Watch together** plays a photo or video and its reaction at the same time.
  Anyone who can see the reaction can watch it this way.
- From there, the two can be made into one clip, with your face and your voice
  in it. The clip can be saved, sent to another Reacti chat, or sent to other
  apps such as WhatsApp or Instagram. The clip is made on the phone.
- A clip sent to another app can carry the words "Made with Reacti" and the
  invite link of the person who shares it. They can switch that off.
- Once something has left Reacti, we cannot delete it for you.
- So send things to, and open things from, people you trust.

**One-time photos and videos** are different. They can be opened once, and they
cannot be forwarded, shared or used in Watch together. On Android the app
blocks screenshots of them. On iPhone it cannot always block them, so it tells
the sender when someone tries. Nothing can stop someone from pointing another
camera at the screen.

## 5. What we keep

- **Your account.** First and last name, username, email, password (stored
  only in a scrambled form that nobody can read), date of birth (to check you
  are 16 or older) and, if you add them, a phone number, a profile photo and a
  cover photo.
- **Your messages.** The text, photos and videos you send, your reactions, the
  emoji you add to messages, and the groups you create or join.
- **Seen and online.** When a message was delivered and read, when you were
  last online, and when you are typing. You can hide "last seen" and "online"
  in Settings.
- **Your contacts, only if you allow it.** The phone numbers in your address
  book are sent to our servers to find which of your contacts use Reacti. They
  are compared and then thrown away. **We do not store them.**
- **How the app is used.** Which features are used, how long things take, and
  error and crash reports. This never includes your messages, photos, videos,
  reactions or contacts. It is linked to a code, not to your name or email.
  You can switch it off in **Settings, About & Data, Usage Data**.
- **Your device.** A code that lets us send you notifications, and basic
  details such as the phone model and the app version. We guess your country
  from the language and region set on your phone. We do not ask for your
  location.
- **Invites.** When someone opens a Reacti invite link, we count that it was
  opened, without knowing who opened it. The first time you open the app, it
  checks once whether you came from an invite link, so it can connect you with
  the friend who invited you.

## 6. Why we use it

- To run the app: your account, your messages, photos, videos and reactions,
  your friends and groups, and your notifications.
- To keep Reacti safe: the minimum age, reports, blocks and stopping abuse.
- To make the app better: seeing what works and fixing errors, only while
  Usage Data is switched on.

We do **not** sell your information, we do not show ads, and we do not follow
you across other companies' apps or websites.

## 7. Who helps us

These companies handle information for us, only to run Reacti:

- **Hostinger** (our servers, in the United Kingdom) and **Cloudflare**
  (delivers photos and videos quickly).
- **Google Firebase** (sends notifications).
- **Amazon Web Services** (United States): delivers live messages to older
  versions of the app.
- **PostHog** (how the app is used) and **Sentry** (crash and error reports),
  both in the European Union, only while Usage Data is switched on.
- **Resend** (United States): sends the emails with your sign-up and
  password codes.
- **Apple and Google**, through their app stores.

We may hand over information when the law requires it.

## 8. How long we keep it

- Your messages, photos, videos and reactions stay until you or the other
  person deletes them, or until the account is deleted.
- **Delete for everyone**, deleting a chat or a group, or deleting an account
  removes the photos, videos and reactions from our servers.
- **Delete for me** hides a message only for you. The other person still has
  it.
- **One-time photos and videos** and their reactions are erased from our
  servers after both have been watched. If that does not happen, they are
  erased after 14 days, and in a group after 24 hours.
- Copies in our backups are gone within 30 days.

## 9. Deleting your account

- **In the app:** Settings, then **Delete Account**. This deletes your account
  for good, with your messages (sent and received), the groups you created,
  and their photos, videos and reactions.
- **Without the app:** email **reacti.ai25@gmail.com** from the email address
  of your account, with the subject "Delete my account". We will confirm and
  finish within 30 days.

## 10. Your rights

You can ask us for a copy of your information, to correct it or to delete it,
by emailing reacti.ai25@gmail.com. Depending on where you live (for example
the European Union or Israel), you may also have the right to object to some
uses of your information and to complain to your data protection authority.

## 11. Age

Reacti is for people aged **16 and over**. We check your date of birth when
you sign up. If you think someone under 16 has an account, tell us and we will
delete it.

## 12. Security

Information travels between the app and our servers over protected
connections (HTTPS). No system is perfectly safe, but we work to protect your
information.

## 13. Community rules

We have **zero tolerance** for harmful content and abusive users.

- You may not send content that is pornographic, violent, hateful or illegal.
- You can block any user and report any message, right in the chat.
- Reports are checked within 24 hours. Users who break these rules are banned
  for good.

## 14. Changes

If we change this policy, we will update the date at the top. For important
changes, we will tell you in the app.

**Questions or requests:** reacti.ai25@gmail.com
