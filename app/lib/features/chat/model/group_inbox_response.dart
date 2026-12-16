import 'package:reacti_app/features/chat/presentation/widget/emoji_reactions.dart';
import 'dart:convert';
import 'package:reacti_app/networks/pagination.dart';
export 'package:reacti_app/networks/pagination.dart';

/// Top-level envelope for the group-conversation inbox endpoint.
///
/// Wraps a [success] flag, a human [message], a numeric [code], and the
/// [data] payload holding the group's messages and pagination.
class GroupInboxResponse {
  /// Whether the request succeeded.
  bool? success;

  /// Human-readable status message returned by the API.
  String? message;

  /// Payload holding the group messages and pagination metadata.
  Data? data;

  /// Numeric status code echoed by the API.
  int? code;

  /// Creates a [GroupInboxResponse]; all fields are optional.
  GroupInboxResponse({this.success, this.message, this.data, this.code});

  /// Returns a copy of this response with the given fields overridden.
  GroupInboxResponse copyWith({
    bool? success,
    String? message,
    Data? data,
    int? code,
  }) => GroupInboxResponse(
    success: success ?? this.success,
    message: message ?? this.message,
    data: data ?? this.data,
    code: code ?? this.code,
  );

  /// Parses a raw JSON [str] into a [GroupInboxResponse].
  factory GroupInboxResponse.fromRawJson(String str) =>
      GroupInboxResponse.fromJson(json.decode(str));

  /// Encodes this response to a raw JSON string.
  String toRawJson() => json.encode(toJson());

  /// Builds a [GroupInboxResponse] from a decoded JSON [json] map.
  factory GroupInboxResponse.fromJson(Map<String, dynamic> json) =>
      GroupInboxResponse(
        success: json["success"],
        message: json["message"],
        data: json["data"] == null ? null : Data.fromJson(json["data"]),
        code: json["code"],
      );

  /// Serializes this response back to a JSON map.
  Map<String, dynamic> toJson() => {
    "success": success,
    "message": message,
    "data": data?.toJson(),
    "code": code,
  };
}

/// Payload of [GroupInboxResponse]: the group messages plus pagination.
class Data {
  /// Group messages on the current page.
  List<Message>? messages;

  /// Pagination metadata for the message list.
  Pagination? pagination;

  /// Whether the signed-in user is an admin of this group; null from a
  /// server that does not send it yet.
  bool? isAdmin;

  /// Creates a [Data] payload; every field is optional.
  Data({this.messages, this.pagination, this.isAdmin});

  /// Returns a copy of this payload with the given fields overridden.
  Data copyWith({
    List<Message>? messages,
    Pagination? pagination,
    bool? isAdmin,
  }) => Data(
    messages: messages ?? this.messages,
    pagination: pagination ?? this.pagination,
    isAdmin: isAdmin ?? this.isAdmin,
  );

  /// Parses a raw JSON [str] into a [Data] payload.
  factory Data.fromRawJson(String str) => Data.fromJson(json.decode(str));

  /// Encodes this payload to a raw JSON string.
  String toRawJson() => json.encode(toJson());

  /// Builds a [Data] payload from a decoded JSON [json] map; a missing
  /// `messages` key yields an empty list rather than null.
  factory Data.fromJson(Map<String, dynamic> json) => Data(
    messages:
        json["messages"] == null
            ? []
            : List<Message>.from(
              json["messages"]!.map((x) => Message.fromJson(x)),
            ),
    pagination:
        json["pagination"] == null
            ? null
            : Pagination.fromJson(json["pagination"]),
    isAdmin: json["is_admin"],
  );

  /// Serializes this payload back to a JSON map.
  Map<String, dynamic> toJson() => {
    "messages":
        messages == null
            ? []
            : List<dynamic>.from(messages!.map((x) => x.toJson())),
    "pagination": pagination?.toJson(),
    "is_admin": isAdmin,
  };
}

/// A single message inside a group conversation.
///
/// Carries server fields (id, sender, group, text, file, blur/view state)
/// plus client-only fields — [isLocal], [localPath], [uploadProgress] —
/// used to render optimistically-inserted messages and reaction uploads
/// while their upload is still in flight.
class Message {
  /// Server identifier of the message; a large temporary value while local.
  int? id;

  /// Identifier of the group the message belongs to.
  int? groupId;

  /// Identifier of the user who sent the message.
  int? senderId;

  /// Text body of the message.
  String? text;

  /// URL of the attached media file, if any.
  String? file;

  /// Delivery status of the message.
  String? status;

  /// Whether the attached media is blurred; loosely typed to tolerate
  /// `1`/`0`, bool or string values from the API.
  dynamic isBlurred;

  /// Whether the message has been viewed; loosely typed for the same reason.
  dynamic isViewed;

  /// Message kind, e.g. `normal` or `reaction`.
  String? messageType;

  /// On a reaction: where the media was, in milliseconds, when its recording
  /// began (negative: the camera started before the media was on screen).
  /// Null when the recording app did not measure it; see [PairTimeline].
  int? mediaOffsetMs;

  /// Whether the sender has edited this message (drives the "edited" label).
  bool? isEdited;

  /// Whether this message was forwarded (drives the "Forwarded" label).
  bool? isForwarded;

  /// Human-readable creation timestamp.
  String? createdAt;

  /// Machine-readable send time (UTC), parsed from the additive `created_at_utc`
  /// field. Used to hide the "Edit" option once the 10-minute window passes;
  /// null when the server didn't provide it (e.g. an optimistic local echo).
  DateTime? sentAtUtc;

  /// Media kind of [file], e.g. `image`, `video`, `reaction`.
  String? mediaType;

  /// Author of the message.
  Sender? sender;

  /// The group the message was sent to.
  Group? group;

  /// The quoted message, when this message is a reply.
  ReplyTo? replyTo;

  /// Client-only flag: true while the message is an unsent optimistic entry.
  bool? isLocal;

  /// Client-only path to the local file being uploaded, used as a placeholder.
  String? localPath;

  /// Client-only upload progress in the range 0.0–1.0.
  double? uploadProgress;

  /// Whether at least one other member has viewed this (our own) message.
  /// Drives the sender's reaction "watched" dot in groups. Defaults to `false`
  /// (including when an older backend omits the field).
  bool seenByOthers;

  /// Whether ALL other members have read this (our own) message. Drives the
  /// group text double-check (two ticks). Defaults to `false`.
  bool seenByAll;

  /// On every other member's phone (two grey ticks), for own messages.
  bool deliveredToAll;

  /// React-to-unlock (Feature 6): whether the viewer has unlocked this
  /// original's reactions (by reacting to it). Others' reactions stay hidden
  /// until true. Defaults to `true` so an older backend that omits the field
  /// fails open (never locks a message it can't gate).
  bool viewerHasReacted;

  /// How many of other members' reactions to this original are still hidden
  /// while it is locked (the "N reactions waiting" count). 0 once unlocked.
  int reactionsWaiting;

  /// One-time media, or a reaction to it: each member opens it once and it is
  /// erased after a day (see the server's GroupOneTimeMediaService).
  bool isOneTime;

  /// A member took a screenshot of this one-time message (iPhone).
  bool oneTimeScreenshot;

  /// This one-timer was erased; the bubble is only its trace now.
  bool oneTimeErased;

  /// WhatsApp-style emoji on this message, one per person.
  List<MessageEmoji> emojis;

  /// For an erased one-timer: how many members reacted, of [oneTimeRecipients].
  int? oneTimeReacted;

  /// How many members a one-timer went to (for its sender, live; for an
  /// erased one, kept with the trace).
  int? oneTimeRecipients;

  /// For the sender's own live one-timer: how many members opened it so far.
  int? oneTimeOpened;

  /// Creates a [Message]; [isLocal] defaults to false (a server message).
  Message({
    this.id,
    this.groupId,
    this.senderId,
    this.text,
    this.file,
    this.status,
    this.isBlurred,
    this.isViewed,
    this.messageType,
    this.mediaOffsetMs,
    this.isEdited,
    this.isForwarded,
    this.createdAt,
    this.sentAtUtc,
    this.mediaType,
    this.sender,
    this.group,
    this.replyTo,
    this.isLocal = false,
    this.localPath,
    this.uploadProgress,
    this.seenByOthers = false,
    this.seenByAll = false,
    this.deliveredToAll = false,
    this.viewerHasReacted = true,
    this.reactionsWaiting = 0,
    this.isOneTime = false,
    this.oneTimeScreenshot = false,
    this.oneTimeErased = false,
    this.emojis = const [],
    this.oneTimeReacted,
    this.oneTimeRecipients,
    this.oneTimeOpened,
  });

  /// Returns a copy of this message with the given fields overridden.
  Message copyWith({
    int? id,
    int? groupId,
    int? senderId,
    String? text,
    String? file,
    String? status,
    dynamic isBlurred,
    dynamic isViewed,
    String? messageType,
    int? mediaOffsetMs,
    bool? isEdited,
    bool? isForwarded,
    String? createdAt,
    DateTime? sentAtUtc,
    String? mediaType,
    Sender? sender,
    Group? group,
    ReplyTo? replyTo,
    bool? isLocal,
    String? localPath,
    double? uploadProgress,
    bool? seenByOthers,
    bool? seenByAll,
    bool? deliveredToAll,
    bool? viewerHasReacted,
    int? reactionsWaiting,
    bool? oneTimeScreenshot,
    bool? oneTimeErased,
    List<MessageEmoji>? emojis,
  }) => Message(
    id: id ?? this.id,
    groupId: groupId ?? this.groupId,
    senderId: senderId ?? this.senderId,
    text: text ?? this.text,
    file: file ?? this.file,
    status: status ?? this.status,
    isBlurred: isBlurred ?? this.isBlurred,
    isViewed: isViewed ?? this.isViewed,
    messageType: messageType ?? this.messageType,
    mediaOffsetMs: mediaOffsetMs ?? this.mediaOffsetMs,
    isEdited: isEdited ?? this.isEdited,
    isForwarded: isForwarded ?? this.isForwarded,
    createdAt: createdAt ?? this.createdAt,
    sentAtUtc: sentAtUtc ?? this.sentAtUtc,
    mediaType: mediaType ?? this.mediaType,
    sender: sender ?? this.sender,
    group: group ?? this.group,
    replyTo: replyTo ?? this.replyTo,
    isLocal: isLocal ?? this.isLocal,
    localPath: localPath ?? this.localPath,
    uploadProgress: uploadProgress ?? this.uploadProgress,
    seenByOthers: seenByOthers ?? this.seenByOthers,
    seenByAll: seenByAll ?? this.seenByAll,
    deliveredToAll: deliveredToAll ?? this.deliveredToAll,
    viewerHasReacted: viewerHasReacted ?? this.viewerHasReacted,
    reactionsWaiting: reactionsWaiting ?? this.reactionsWaiting,
    isOneTime: isOneTime,
    oneTimeScreenshot: oneTimeScreenshot ?? this.oneTimeScreenshot,
    oneTimeErased: oneTimeErased ?? this.oneTimeErased,
    emojis: emojis ?? this.emojis,
    oneTimeReacted: oneTimeReacted,
    oneTimeRecipients: oneTimeRecipients,
    oneTimeOpened: oneTimeOpened,
  );

  /// Parses a raw JSON [str] into a [Message].
  factory Message.fromRawJson(String str) => Message.fromJson(json.decode(str));

  /// Encodes this message to a raw JSON string.
  String toRawJson() => json.encode(toJson());

  /// Builds a [Message] from a decoded JSON [json] map; the client-only
  /// fields are reset since server payloads never carry them.
  factory Message.fromJson(Map<String, dynamic> json) => Message(
    id: json["id"],
    groupId: json["group_id"],
    senderId: json["sender_id"],
    text: json["text"],
    file: json["file"],
    status: json["status"],
    isBlurred: json["is_blurred"],
    isViewed: json["is_viewed"],
    messageType: json["message_type"],
    mediaOffsetMs: (json["media_offset_ms"] as num?)?.toInt(),
    isEdited: json["is_edited"],
    isForwarded: json["is_forwarded"],
    createdAt: json["created_at"],
    sentAtUtc:
        json["created_at_utc"] == null
            ? null
            : DateTime.tryParse(json["created_at_utc"])?.toUtc(),
    mediaType: json["media_type"],
    sender: json["sender"] == null ? null : Sender.fromJson(json["sender"]),
    group: json["group"] == null ? null : Group.fromJson(json["group"]),
    replyTo:
        json["reply_to"] == null ? null : ReplyTo.fromJson(json["reply_to"]),
    isLocal: false,
    localPath: null,
    uploadProgress: null,
    seenByOthers: json["seen_by_others"] ?? false,
    seenByAll: json["seen_by_all"] ?? false,
    deliveredToAll: json["delivered_to_all"] ?? false,
    viewerHasReacted: json["viewer_has_reacted"] ?? true,
    reactionsWaiting: json["reactions_waiting"] ?? 0,
    isOneTime: json["is_one_time"] == true,
    oneTimeScreenshot: json["one_time_screenshot"] == true,
    oneTimeErased: json["one_time_erased"] == true,
    emojis: parseEmojis(json["emojis"]),
    oneTimeReacted: json["one_time_reacted"],
    oneTimeRecipients: json["one_time_recipients"],
    oneTimeOpened: json["one_time_opened"],
  );

  /// Serializes this message back to a JSON map.
  Map<String, dynamic> toJson() => {
    "id": id,
    "group_id": groupId,
    "sender_id": senderId,
    "text": text,
    "file": file,
    "status": status,
    "is_blurred": isBlurred,
    "is_viewed": isViewed,
    "message_type": messageType,
    "media_offset_ms": mediaOffsetMs,
    "is_edited": isEdited,
    "is_forwarded": isForwarded,
    "created_at": createdAt,
    "created_at_utc": sentAtUtc?.toIso8601String(),
    "media_type": mediaType,
    "sender": sender?.toJson(),
    "group": group?.toJson(),
    "reply_to": replyTo?.toJson(),
    "isLocal": isLocal,
    "local_path": localPath,
    "upload_progress": uploadProgress,
    "seen_by_others": seenByOthers,
    "seen_by_all": seenByAll,
    "delivered_to_all": deliveredToAll,
    "viewer_has_reacted": viewerHasReacted,
    "reactions_waiting": reactionsWaiting,
    "is_one_time": isOneTime,
    "one_time_screenshot": oneTimeScreenshot,
    "one_time_erased": oneTimeErased,
    "emojis": emojisToJson(emojis),
    "one_time_reacted": oneTimeReacted,
    "one_time_recipients": oneTimeRecipients,
    "one_time_opened": oneTimeOpened,
  };
}

/// Minimal group descriptor embedded on a [Message].
class Group {
  /// Identifier of the group.
  int? id;

  /// Display name of the group.
  String? name;

  /// Avatar image URL of the group.
  String? avatar;

  /// Creates a [Group]; all fields are optional.
  Group({this.id, this.name, this.avatar});

  /// Returns a copy of this [Group] with the given fields overridden.
  Group copyWith({int? id, String? name, String? avatar}) => Group(
    id: id ?? this.id,
    name: name ?? this.name,
    avatar: avatar ?? this.avatar,
  );

  /// Parses a raw JSON [str] into a [Group].
  factory Group.fromRawJson(String str) => Group.fromJson(json.decode(str));

  /// Encodes this [Group] to a raw JSON string.
  String toRawJson() => json.encode(toJson());

  /// Builds a [Group] from a decoded JSON [json] map.
  factory Group.fromJson(Map<String, dynamic> json) =>
      Group(id: json["id"], name: json["name"], avatar: json["avatar"]);

  /// Serializes this [Group] back to a JSON map.
  Map<String, dynamic> toJson() => {"id": id, "name": name, "avatar": avatar};
}

/// Author of a group [Message]; a trimmed user profile.
class Sender {
  /// Identifier of the user.
  int? id;

  /// First name of the user.
  String? firstName;

  /// Last name of the user.
  String? lastName;

  /// Avatar image URL of the user.
  String? avatar;

  /// Creates a [Sender]; all fields are optional.
  Sender({this.id, this.firstName, this.lastName, this.avatar});

  /// Returns a copy of this [Sender] with the given fields overridden.
  Sender copyWith({
    int? id,
    String? firstName,
    String? lastName,
    String? avatar,
  }) => Sender(
    id: id ?? this.id,
    firstName: firstName ?? this.firstName,
    lastName: lastName ?? this.lastName,
    avatar: avatar ?? this.avatar,
  );

  /// Parses a raw JSON [str] into a [Sender].
  factory Sender.fromRawJson(String str) => Sender.fromJson(json.decode(str));

  /// Encodes this [Sender] to a raw JSON string.
  String toRawJson() => json.encode(toJson());

  /// Builds a [Sender] from a decoded JSON [json] map.
  factory Sender.fromJson(Map<String, dynamic> json) => Sender(
    id: json["id"],
    firstName: json["first_name"],
    lastName: json["last_name"],
    avatar: json["avatar"],
  );

  /// Serializes this [Sender] back to a JSON map.
  Map<String, dynamic> toJson() => {
    "id": id,
    "first_name": firstName,
    "last_name": lastName,
    "avatar": avatar,
  };
}

/// Quoted-message model for a group [Message] reply.
///
/// A trimmed copy of the original group message used to render the quoted
/// preview above the reply.
class ReplyTo {
  /// Identifier of the quoted original message.
  int? id;

  /// Identifier of the original message's author.
  int? senderId;

  /// Text body of the original message.
  String? text;

  /// URL of the original message's media attachment.
  String? file;

  /// Media kind of the original attachment.
  String? mediaType;

  /// Whether the original media is blurred; loosely typed to tolerate
  /// `1`/`0`, bool or string values from the API.
  dynamic isBlurred;

  /// Author of the original message.
  Sender? sender;

  /// Creates a [ReplyTo]; all fields are optional.
  ReplyTo({
    this.id,
    this.senderId,
    this.text,
    this.file,
    this.mediaType,
    this.isBlurred,
    this.sender,
  });

  /// Returns a copy of this [ReplyTo] with the given fields overridden.
  ReplyTo copyWith({
    int? id,
    int? senderId,
    String? text,
    String? file,
    String? mediaType,
    dynamic isBlurred,
    Sender? sender,
  }) => ReplyTo(
    id: id ?? this.id,
    senderId: senderId ?? this.senderId,
    text: text ?? this.text,
    file: file ?? this.file,
    mediaType: mediaType ?? this.mediaType,
    isBlurred: isBlurred ?? this.isBlurred,
    sender: sender ?? this.sender,
  );

  /// Parses a raw JSON [str] into a [ReplyTo].
  factory ReplyTo.fromRawJson(String str) => ReplyTo.fromJson(json.decode(str));

  /// Encodes this [ReplyTo] to a raw JSON string.
  String toRawJson() => json.encode(toJson());

  /// Builds a [ReplyTo] from a decoded JSON [json] map.
  factory ReplyTo.fromJson(Map<String, dynamic> json) => ReplyTo(
    id: json["id"],
    senderId: json["sender_id"],
    text: json["text"],
    file: json["file"],
    mediaType: json["media_type"],
    isBlurred: json["is_blurred"],
    sender: json["sender"] == null ? null : Sender.fromJson(json["sender"]),
  );

  /// Serializes this [ReplyTo] back to a JSON map.
  Map<String, dynamic> toJson() => {
    "id": id,
    "sender_id": senderId,
    "text": text,
    "file": file,
    "media_type": mediaType,
    "is_blurred": isBlurred,
    "sender": sender?.toJson(),
  };
}
