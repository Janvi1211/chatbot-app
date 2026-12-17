public with sharing class ChatGroupController {

    public static final Integer MAX_MEMBERS = 256;
    private static final String ROLE_ADMIN = 'Admin';
    private static final String ROLE_MEMBER = 'Member';
    private static final Datetime EPOCH = Datetime.newInstance(1970, 1, 1);

    // ===================== helpers =====================
    public static Set<Id> activeGroupIds(Id userId) {
        Set<Id> ids = new Set<Id>();
        for (Chat_Group_Member__c m : [
            SELECT Conversation__c FROM Chat_Group_Member__c
            WHERE User__c = :userId AND Is_Active__c = true
        ]) { ids.add(m.Conversation__c); }
        return ids;
    }

    public static Boolean isActiveMember(Id groupId, Id userId) {
        if (groupId == null || userId == null) { return false; }
        return [SELECT COUNT() FROM Chat_Group_Member__c
                WHERE Conversation__c = :groupId AND User__c = :userId AND Is_Active__c = true] > 0;
    }

    private static Chat_Group_Member__c memberOf(Id groupId, Id userId) {
        List<Chat_Group_Member__c> l = [
            SELECT Id, Role__c, Joined_Time__c, Last_Read_Time__c, Last_Delivered_Time__c, Is_Active__c
            FROM Chat_Group_Member__c
            WHERE Conversation__c = :groupId AND User__c = :userId AND Is_Active__c = true
            LIMIT 1
        ];
        return l.isEmpty() ? null : l[0];
    }

    public static Chat_Group_Member__c requireMember(Id groupId, Id userId) {
        Chat_Group_Member__c m = memberOf(groupId, userId);
        if (m == null) { throw new AuraHandledException('NOT_A_MEMBER'); }
        return m;
    }

    private static void requireAdmin(Id groupId, Id userId) {
        if (requireMember(groupId, userId).Role__c != ROLE_ADMIN) {
            throw new AuraHandledException('NOT_ADMIN');
        }
    }

    private static Chat_Group_Member__c newMember(Id groupId, Id userId, String role, Datetime now) {
        return new Chat_Group_Member__c(
            Conversation__c = groupId, User__c = userId, Role__c = role,
            Is_Active__c = true, Joined_Time__c = now, First_Joined_Time__c = now,
            Last_Read_Time__c = now, Last_Delivered_Time__c = now
        );
    }

    private static String nameOf(Id userId) {
        List<Chat_User__c> u = [SELECT Full_Name__c FROM Chat_User__c WHERE Id = :userId LIMIT 1];
        return u.isEmpty() ? 'Someone' : u[0].Full_Name__c;
    }

    private static Id creatorOf(Id groupId) {
        List<Chat_Conversation__c> l = [SELECT Created_By__c FROM Chat_Conversation__c WHERE Id = :groupId LIMIT 1];
        return l.isEmpty() ? null : l[0].Created_By__c;
    }

    private static Datetime readAt(Chat_Group_Member__c m) {
        return m.Last_Read_Time__c == null ? EPOCH : m.Last_Read_Time__c;
    }

    public static void touchConversation(Id groupId, String text, Datetime now) {
        update new Chat_Conversation__c(
            Id = groupId, Last_Message__c = text.abbreviate(255), Last_Message_Time__c = now
        );
    }

    private static void systemMessage(Id groupId, Id actorId, String text, Datetime now) {
        insert new Chat_Room__c(
            Conversation__c = groupId, Sender__c = actorId, Message__c = text,
            Is_System__c = true, Sent_Time__c = now, Delivered__c = false, Is_Read__c = false
        );
        touchConversation(groupId, text, now);
    }

    // tells every client to refresh its group list (and the open chat)
    private static void publishInfo(Id groupId) {
        EventBus.publish(new Chat_Message_Event__e(
            Conversation_Id__c = String.valueOf(groupId), Event_Type__c = 'GINFO'
        ));
    }

    public static Chat_Message_Event__e baseEvent(Chat_Room__c room, String type, String tempId) {
        return new Chat_Message_Event__e(
            Temp_Id__c = tempId,
            Chat_Room_Id__c = String.valueOf(room.Id),
            Sender_Id__c = String.valueOf(room.Sender__c),
            Conversation_Id__c = String.valueOf(room.Conversation__c),
            Message__c = room.Message__c,
            Sent_Time__c = room.Sent_Time__c,
            Delivered__c = false,
            Event_Type__c = type,
            Reply_Data__c = room.Reply_Data__c
        );
    }

    // ===================== list / read =====================
    
    @AuraEnabled
    public static List<Map<String, Object>> getMyGroups(Id userId) {

        List<Map<String, Object>> out = new List<Map<String, Object>>();

        Map<Id, Chat_Group_Member__c> mine = new Map<Id, Chat_Group_Member__c>();
        Set<Id> activeIds = new Set<Id>();

        // Get BOTH active and left groups
        for (Chat_Group_Member__c m : [
            SELECT Conversation__c, Role__c, Last_Read_Time__c, Joined_Time__c, Is_Active__c
            FROM Chat_Group_Member__c
            WHERE User__c = :userId
        ]) {
            mine.put(m.Conversation__c, m);
            if (m.Is_Active__c) {
                activeIds.add(m.Conversation__c);
            }
        }
        if (mine.isEmpty()) {
            return out;
        }

        // Count only active members
        Map<Id, Integer> counts = new Map<Id, Integer>();
        for (AggregateResult ar : [
            SELECT Conversation__c gid, COUNT(Id) n
            FROM Chat_Group_Member__c
            WHERE Conversation__c IN :mine.keySet()
            AND Is_Active__c = true
            GROUP BY Conversation__c
        ]) {
            counts.put(
                (Id) ar.get('gid'),
                Integer.valueOf(ar.get('n'))
            );
        }

        // Unread count only for active groups
        Map<Id, Integer> unread = new Map<Id, Integer>();
        if (!activeIds.isEmpty()) {

            Datetime minRead = System.now();
            for (Chat_Group_Member__c m : mine.values()) {
                if (m.Is_Active__c && readAt(m) < minRead) {
                    minRead = readAt(m);
                }
            }
            for (Chat_Room__c r : [
                SELECT Conversation__c, Sent_Time__c
                FROM Chat_Room__c
                WHERE Conversation__c IN :activeIds
                AND Sender__c != :userId
                AND Is_System__c = false
                AND Sent_Time__c > :minRead
                LIMIT 5000
            ]) {
                if (r.Sent_Time__c > readAt(mine.get(r.Conversation__c))) {
                    Integer cur = unread.containsKey(r.Conversation__c) ? unread.get(r.Conversation__c) : 0;
                    unread.put(r.Conversation__c, cur + 1);
                }
            }
        }

        // Fetch all groups including left groups
        List<Chat_Conversation__c> groups = [
            SELECT Id, Group_Name__c, Last_Message_Time__c, Last_Message__c
            FROM Chat_Conversation__c
            WHERE Id IN :mine.keySet()
            AND Is_Group__c = true
            ORDER BY Last_Message_Time__c DESC NULLS LAST
        ];

        Set<Id> unnamed = new Set<Id>();
        for (Chat_Conversation__c g : groups) {
            if (String.isBlank(g.Group_Name__c)) {
                unnamed.add(g.Id);
            }
        }

        Map<Id, String> fallback = memberNamesFor(unnamed, userId);
        for (Chat_Conversation__c g : groups) {
            Chat_Group_Member__c myMembership = mine.get(g.Id);
            Boolean isUnnamed = String.isBlank(g.Group_Name__c);
            Boolean isLeft = !myMembership.Is_Active__c;
            Map<String, Object> row = new Map<String, Object>();
            row.put('Id', g.Id);
            row.put('Full_Name__c', isUnnamed ? (fallback.containsKey(g.Id) ? fallback.get(g.Id) : 'Group') : g.Group_Name__c);
            row.put('isUnnamed', isUnnamed);
            row.put('isGroup', true);
            row.put('isLeft', isLeft);
            row.put('memberCount', counts.containsKey(g.Id) ? counts.get(g.Id) : 0);
            row.put('isAdmin', !isLeft && myMembership.Role__c == ROLE_ADMIN);
            row.put('unreadCount', isLeft ? 0 : (unread.containsKey(g.Id) ? unread.get(g.Id) : 0));
            row.put('Online_Status__c', false);
            row.put('Last_Message__c', g.Last_Message__c);
            out.add(row);
        }
        return out;
    }

    @AuraEnabled
    public static List<Chat_Room__c> getGroupMessages(Id groupId, Id userId) {
        List<Chat_Group_Member__c> memberships = [
            SELECT Id, Joined_Time__c, First_Joined_Time__c,
                Is_Active__c, Left_Time__c, Rejoined_Time__c
            FROM Chat_Group_Member__c
            WHERE Conversation__c = :groupId AND User__c = :userId
            LIMIT 1
        ];
        if (memberships.isEmpty()) { throw new AuraHandledException('NOT_A_MEMBER'); }

        Chat_Group_Member__c me = memberships[0];
        Datetime first = me.First_Joined_Time__c != null ? me.First_Joined_Time__c
            : (me.Joined_Time__c == null ? EPOCH : me.Joined_Time__c);

        // active member: everything from the first join; left member: only up to the time they left
        Datetime upper = Datetime.newInstance(2999, 1, 1);
        if (me.Is_Active__c != true && me.Left_Time__c != null) { upper = me.Left_Time__c; }

        String uid = String.valueOf(userId);
        List<Chat_Room__c> out = new List<Chat_Room__c>();
        for (Chat_Room__c r : [
            SELECT Id, CreatedDate, Conversation__c, Sender__c, Receiver__c, Message__c,
                Sent_Time__c, Receive_Time__c, Delivered__c, Is_Read__c, Is_Edited__c, Is_Deleted__c,
                Is_System__c, Message_Type__c, Attachment_Id__c, Attachment_Name__c,
                File_Size__c, Extra_Attachments__c, Reactions__c, Is_Pinned__c,
                Reply_Data__c, Pinned_Time__c, Deleted_For__c
            FROM Chat_Room__c
            WHERE Conversation__c = :groupId
            AND Sent_Time__c >= :first
            AND Sent_Time__c <= :upper
            ORDER BY Sent_Time__c ASC
        ]) {
            // Exclude messages sent between leave and re-add
            if (
                me.Left_Time__c != null &&
                me.Rejoined_Time__c != null &&
                r.Sent_Time__c > me.Left_Time__c &&
                r.Sent_Time__c < me.Rejoined_Time__c
            ) {
                continue;
            }
            // Existing delete-for-me logic
            if (r.Deleted_For__c != null && r.Deleted_For__c.contains(uid)) {
                continue;
            }
            r.Deleted_For__c = null;
            out.add(r);
        }
        return out;
    }

    @AuraEnabled
    public static void markGroupRead(Id groupId, Id userId) {
        bumpReceipt(groupId, userId, true);
    }

    @AuraEnabled
    public static void markGroupDelivered(Id groupId, Id userId) {
        bumpReceipt(groupId, userId, false);
    }

    // app opened / list reloaded: everything sent while I was offline counts as delivered
    @AuraEnabled
    public static void markAllGroupsDelivered(Id userId) {
        Datetime now = System.now();
        List<Chat_Group_Member__c> upd = new List<Chat_Group_Member__c>();
        List<Id> notify = new List<Id>();
        for (Chat_Group_Member__c m : [
            SELECT Id, Conversation__c, Last_Delivered_Time__c, Last_Read_Time__c,
                Conversation__r.Last_Message_Time__c
            FROM Chat_Group_Member__c
            WHERE User__c = :userId AND Is_Active__c = true
        ]) {
            Datetime lastMsg = m.Conversation__r.Last_Message_Time__c;
            if (lastMsg == null || deliveredAt(m) >= lastMsg) { continue; }
            m.Last_Delivered_Time__c = now;
            upd.add(m);
            notify.add(m.Conversation__c);
        }
        if (upd.isEmpty()) { return; }
        update upd;
        for (Id gid : notify) { publishReceipt(gid, userId); }
    }

    // thresholds for the sender's ticks (everyone except me)
    @AuraEnabled
    public static Map<String, Object> getGroupReceipts(Id groupId, Id userId) {
        requireMember(groupId, userId);
        Datetime dMin = null;
        Datetime rMin = null;
        for (Chat_Group_Member__c m : [
            SELECT Last_Delivered_Time__c, Last_Read_Time__c FROM Chat_Group_Member__c
            WHERE Conversation__c = :groupId AND Is_Active__c = true AND User__c != :userId
        ]) {
            Datetime r = readAt(m);
            Datetime d = deliveredAt(m);
            if (rMin == null || r < rMin) { rMin = r; }
            if (dMin == null || d < dMin) { dMin = d; }
        }
        Map<String, Object> res = new Map<String, Object>();
        res.put('deliveredAll', dMin == null ? null : dMin.getTime());   // ms since epoch
        res.put('readAll', rMin == null ? null : rMin.getTime());
        return res;
    }

    // "Clear chat" inside a group = delete-for-me on every message
    public static void clearGroupChatForUser(Id groupId, Id userId) {
        if ([SELECT COUNT() FROM Chat_Group_Member__c WHERE Conversation__c = :groupId AND User__c = :userId] == 0) {
            throw new AuraHandledException('NOT_A_MEMBER');
        }
        String uid = String.valueOf(userId);
        List<Chat_Room__c> rooms = new List<Chat_Room__c>();
        for (Chat_Room__c r : [SELECT Id, Deleted_For__c FROM Chat_Room__c WHERE Conversation__c = :groupId]) {
            String cur = r.Deleted_For__c == null ? '' : r.Deleted_For__c;
            if (cur.contains(uid)) { continue; }
            r.Deleted_For__c = cur == '' ? uid : cur + ',' + uid;
            rooms.add(r);
        }
        if (!rooms.isEmpty()) { update rooms; }
    }

    // ===================== messaging =====================
    @AuraEnabled
    public static void sendGroupMessage(Id senderId, Id groupId, String message, String tempId, String replyData) {
        requireMember(groupId, senderId);
        if (String.isBlank(message)) { return; }
        Datetime now = System.now();
        Chat_Room__c room = new Chat_Room__c(
            Conversation__c = groupId, Sender__c = senderId, Message__c = message,
            Sent_Time__c = now, Delivered__c = false, Is_Read__c = false, Reply_Data__c = replyData
        );
        insert room;
        touchConversation(groupId, message, now);
        EventBus.publish(baseEvent(room, 'GNEW', tempId));
    }

    // ===================== create / manage =====================
    @AuraEnabled
    public static String createGroup(Id creatorId, String groupName, List<Id> memberIds) {
        String name = String.isBlank(groupName) ? null : groupName.trim();
        if (name != null && name.length() > 80) { throw new AuraHandledException('INVALID_NAME'); }

        Set<Id> others = new Set<Id>();
        if (memberIds != null) { others.addAll(memberIds); }
        others.remove(creatorId);
        if (others.isEmpty()) { throw new AuraHandledException('NO_MEMBERS'); }
        if (others.size() + 1 > MAX_MEMBERS) { throw new AuraHandledException('TOO_MANY_MEMBERS'); }

        Map<Id, Chat_User__c> users = new Map<Id, Chat_User__c>([
            SELECT Id, Full_Name__c FROM Chat_User__c WHERE Id IN :others OR Id = :creatorId
        ]);
        if (!users.containsKey(creatorId) || users.size() != others.size() + 1) {
            throw new AuraHandledException('INVALID_USERS');
        }

        Datetime now = System.now();
        Chat_Conversation__c g = new Chat_Conversation__c(
            Is_Group__c = true, Group_Name__c = name, Created_By__c = creatorId,
            Last_Message__c = 'Group created', Last_Message_Time__c = now
        );
        insert g;

        List<Chat_Group_Member__c> ms = new List<Chat_Group_Member__c>{ newMember(g.Id, creatorId, ROLE_ADMIN, now) };
        for (Id u : others) { ms.add(newMember(g.Id, u, ROLE_MEMBER, now)); }
        insert ms;

        String creatorName = users.get(creatorId).Full_Name__c;
        String message = creatorName + ' created a group';
        if (!String.isBlank(name)) {
            message += ' "' + name + '"';
        }

        systemMessage(g.Id, creatorId, message, now);
        publishInfo(g.Id);
        return String.valueOf(g.Id);
    }

    @AuraEnabled
    public static Map<String, Object> getGroupDetails(Id groupId, Id userId) {
        Chat_Group_Member__c me = requireMember(groupId, userId);
        Chat_Conversation__c g = [
            SELECT Group_Name__c, Created_By__c FROM Chat_Conversation__c WHERE Id = :groupId LIMIT 1
        ];

        List<Map<String, Object>> members = new List<Map<String, Object>>();
        for (Chat_Group_Member__c m : [
            SELECT User__c, User__r.Full_Name__c, Role__c FROM Chat_Group_Member__c
            WHERE Conversation__c = :groupId AND Is_Active__c = true
            ORDER BY Role__c ASC, User__r.Full_Name__c ASC
        ]) {
            Map<String, Object> row = new Map<String, Object>();
            row.put('userId', m.User__c);
            row.put('name', m.User__r.Full_Name__c);
            row.put('isAdmin', m.Role__c == ROLE_ADMIN);
            row.put('isMe', m.User__c == userId);
            row.put('isCreator', m.User__c == g.Created_By__c);
            members.add(row);
        }

        List<String> otherNames = new List<String>();
        for (Map<String, Object> member : members) {
            if ((Boolean) member.get('isMe') == true) { continue; }
            String n = (String) member.get('name');
            if (!String.isBlank(n)) { otherNames.add(n); }
        }
        String displayName = String.isBlank(g.Group_Name__c) ? String.join(otherNames, ', ') : g.Group_Name__c;

        Map<String, Object> res = new Map<String, Object>();
        res.put('name', g.Group_Name__c);          // real name (may be null)
        res.put('displayName', displayName);       // what to show
        res.put('isAdmin', me.Role__c == ROLE_ADMIN);
        res.put('members', members);
        return res;
    }

    @AuraEnabled
    public static void addMembers(Id groupId, Id actorId, List<Id> userIds) {
        requireAdmin(groupId, actorId);
        Set<Id> wanted = new Set<Id>();
        if (userIds != null) { wanted.addAll(userIds); }
        if (wanted.isEmpty()) { throw new AuraHandledException('NO_MEMBERS'); }

        Map<Id, Chat_Group_Member__c> existing = new Map<Id, Chat_Group_Member__c>();
        Integer active = 0;
        for (Chat_Group_Member__c m : [
            SELECT Id, User__c, Is_Active__c, Joined_Time__c, First_Joined_Time__c, Left_Time__c
            FROM Chat_Group_Member__c WHERE Conversation__c = :groupId
        ]) {
            existing.put(m.User__c, m);
            if (m.Is_Active__c) { active++; }
        }
        Map<Id, Chat_User__c> users = new Map<Id, Chat_User__c>([
            SELECT Id, Full_Name__c FROM Chat_User__c WHERE Id IN :wanted
        ]);

        Datetime now = System.now();
        Id creator = creatorOf(groupId);
        List<Chat_Group_Member__c> rows = new List<Chat_Group_Member__c>();
        List<String> names = new List<String>();
        for (Id u : wanted) {
            if (!users.containsKey(u)) { continue; }
            Chat_Group_Member__c m = existing.get(u);
            if (m != null && m.Is_Active__c) { continue; }
            if (m == null) {
                m = newMember(groupId, u, ROLE_MEMBER, now);
            } else {   // re-adding someone who left / was removed
                m.Is_Active__c = true;
                m.Role__c = (u == creator) ? ROLE_ADMIN : ROLE_MEMBER;
                if (m.First_Joined_Time__c == null) { m.First_Joined_Time__c = m.Joined_Time__c; }
                m.Rejoined_Time__c = now;
                // m.Left_Time__c = null;
                m.Last_Read_Time__c = now;
                m.Last_Delivered_Time__c = now;
            }
            rows.add(m);
            names.add(users.get(u).Full_Name__c);
        }
        if (rows.isEmpty()) { return; }
        if (active + rows.size() > MAX_MEMBERS) { throw new AuraHandledException('TOO_MANY_MEMBERS'); }

        upsert rows;
        systemMessage(groupId, actorId, nameOf(actorId) + ' added ' + String.join(names, ', '), now);
        publishInfo(groupId);
    }

    private static Datetime deliveredAt(Chat_Group_Member__c m) {
        Datetime r = readAt(m);
        return (m.Last_Delivered_Time__c == null || m.Last_Delivered_Time__c < r) ? r : m.Last_Delivered_Time__c;
    }

    // tells clients "someone's receipt changed" (no Platform Event object needed)
    private static void publishReceipt(Id groupId, Id readerId) {
        EventBus.publish(new Chat_Message_Event__e(
            Conversation_Id__c = String.valueOf(groupId),
            Sender_Id__c = String.valueOf(readerId),
            Event_Type__c = 'GRECEIPT'
        ));
    }

    // read = true  -> member opened the chat (read + delivered)
    // read = false -> member's client received the message (delivered)
    private static void bumpReceipt(Id groupId, Id userId, Boolean read) {
        List<Chat_Group_Member__c> ms = [
            SELECT Id, User__c, Last_Delivered_Time__c, Last_Read_Time__c
            FROM Chat_Group_Member__c
            WHERE Conversation__c = :groupId AND Is_Active__c = true
        ];
        Chat_Group_Member__c me = null;
        List<Datetime> vals = new List<Datetime>();
        for (Chat_Group_Member__c m : ms) {
            if (m.User__c == userId) { me = m; }
            vals.add(read ? readAt(m) : deliveredAt(m));
        }
        if (me == null) { return; }

        List<Chat_Conversation__c> conv = [
            SELECT Last_Message_Time__c FROM Chat_Conversation__c WHERE Id = :groupId LIMIT 1
        ];
        Datetime lastMsg = conv.isEmpty() ? null : conv[0].Last_Message_Time__c;
        Datetime old = read ? readAt(me) : deliveredAt(me);
        if (lastMsg == null || old >= lastMsg) { return; }   // nothing new for this member

        vals.sort();
        Datetime second = vals.size() > 1 ? vals[1] : vals[0];

        Datetime now = System.now();
        me.Last_Delivered_Time__c = now;
        if (read) { me.Last_Read_Time__c = now; }
        update me;

        // only the two slowest members can change what the sender sees
        if (old <= second) { publishReceipt(groupId, userId); }
    }

    @AuraEnabled
    public static void removeMember(Id groupId, Id actorId, Id targetId) {
        requireAdmin(groupId, actorId);
        if (actorId == targetId) { throw new AuraHandledException('USE_LEAVE'); }
        if (targetId == creatorOf(groupId)) { throw new AuraHandledException('CREATOR_PROTECTED'); }
        Chat_Group_Member__c t = memberOf(groupId, targetId);
        if (t == null) { return; }
        Datetime now = System.now();
        t.Is_Active__c = false;
        t.Left_Time__c = now;
        t.Rejoined_Time__c = null;
        update t;
        systemMessage(groupId, actorId, nameOf(actorId) + ' removed ' + nameOf(targetId), now);
        publishInfo(groupId);
    }

    @AuraEnabled
    public static void setAdmin(Id groupId, Id actorId, Id targetId, Boolean makeAdmin) {
        requireAdmin(groupId, actorId);
        Chat_Group_Member__c t = memberOf(groupId, targetId);
        if (t == null) { throw new AuraHandledException('NOT_A_MEMBER'); }
        if (makeAdmin != true && targetId == creatorOf(groupId)) {
            throw new AuraHandledException('CREATOR_PROTECTED');   // creator is always admin
        }
        if (makeAdmin != true && t.Role__c == ROLE_ADMIN) {
            Integer admins = [SELECT COUNT() FROM Chat_Group_Member__c
                              WHERE Conversation__c = :groupId AND Is_Active__c = true AND Role__c = :ROLE_ADMIN];
            if (admins < 2) { throw new AuraHandledException('LAST_ADMIN'); }
        }
        t.Role__c = makeAdmin == true ? ROLE_ADMIN : ROLE_MEMBER;
        update t;
        systemMessage(groupId, actorId,
            nameOf(targetId) + (makeAdmin == true ? ' is now an admin' : ' is no longer an admin'), System.now());
        publishInfo(groupId);
    }

    @AuraEnabled
    public static void renameGroup(Id groupId, Id actorId, String newName) {
        requireAdmin(groupId, actorId);
        String n = String.isBlank(newName) ? '' : newName.trim();
        if (n == '' || n.length() > 80) { throw new AuraHandledException('INVALID_NAME'); }
        update new Chat_Conversation__c(Id = groupId, Group_Name__c = n);
        systemMessage(groupId, actorId, nameOf(actorId) + ' renamed the group to "' + n + '"', System.now());
        publishInfo(groupId);
    }

    @AuraEnabled
    public static void leaveGroup(Id groupId, Id userId) {
        Chat_Group_Member__c me = requireMember(groupId, userId);
        Datetime now = System.now();
        me.Is_Active__c = false;
        me.Left_Time__c = now;
        me.Rejoined_Time__c = null;
        update me;

        List<Chat_Group_Member__c> rest = [
            SELECT Id, Role__c FROM Chat_Group_Member__c
            WHERE Conversation__c = :groupId AND Is_Active__c = true ORDER BY Joined_Time__c ASC
        ];
        Boolean hasAdmin = false;
        for (Chat_Group_Member__c m : rest) { if (m.Role__c == ROLE_ADMIN) { hasAdmin = true; } }
        if (!rest.isEmpty() && !hasAdmin) {
            rest[0].Role__c = ROLE_ADMIN;
            update rest[0];
        }
        systemMessage(groupId, userId, nameOf(userId) + ' left', now);
        publishInfo(groupId);
    }

    // fallback display name for unnamed groups: the OTHER members' names (like WhatsApp/Teams)
    private static Map<Id, String> memberNamesFor(Set<Id> groupIds, Id viewerId) {
        Map<Id, String> out = new Map<Id, String>();
        if (groupIds == null || groupIds.isEmpty()) { return out; }

        Map<Id, List<String>> byGroup = new Map<Id, List<String>>();
        for (Chat_Group_Member__c m : [
            SELECT Conversation__c, User__r.Full_Name__c
            FROM Chat_Group_Member__c
            WHERE Conversation__c IN :groupIds AND Is_Active__c = true AND User__c != :viewerId
            ORDER BY User__r.Full_Name__c
        ]) {
            if (!byGroup.containsKey(m.Conversation__c)) { byGroup.put(m.Conversation__c, new List<String>()); }
            if (String.isNotBlank(m.User__r.Full_Name__c)) { byGroup.get(m.Conversation__c).add(m.User__r.Full_Name__c); }
        }
        for (Id gid : byGroup.keySet()) {
            out.put(gid, String.join(byGroup.get(gid), ', ').abbreviate(120));
        }
        return out;
    }

    // WhatsApp-style "Message info". Only the sender can open it.
    // Group: per member read / delivered / pending. 1:1: overall status of the single receiver.
    @AuraEnabled
    public static Map<String, Object> getMessageInfo(Id messageId, Id userId) {
        List<Chat_Room__c> rs = [
            SELECT Id, Sender__c, Receiver__c, Conversation__c, Message__c, Attachment_Name__c,
                Sent_Time__c, CreatedDate, Is_Read__c, Delivered__c, Is_System__c, Is_Deleted__c
            FROM Chat_Room__c WHERE Id = :messageId LIMIT 1
        ];
        if (rs.isEmpty()) { throw new AuraHandledException('NOT_FOUND'); }
        Chat_Room__c r = rs[0];
        if (r.Sender__c != userId) { throw new AuraHandledException('NOT_ALLOWED'); }
        if (r.Is_System__c == true || r.Is_Deleted__c == true) { throw new AuraHandledException('NOT_AVAILABLE'); }

        Datetime sent = r.Sent_Time__c != null ? r.Sent_Time__c : r.CreatedDate;
        Boolean isGroup = r.Receiver__c == null && r.Conversation__c != null;

        List<Map<String, Object>> readBy = new List<Map<String, Object>>();
        List<Map<String, Object>> deliveredTo = new List<Map<String, Object>>();
        List<Map<String, Object>> pending = new List<Map<String, Object>>();

        if (isGroup) {
            requireMember(r.Conversation__c, userId);
            for (Chat_Group_Member__c m : [
                SELECT User__c, User__r.Full_Name__c, Last_Read_Time__c, Last_Delivered_Time__c,
                    Joined_Time__c, First_Joined_Time__c, Left_Time__c, Rejoined_Time__c
                FROM Chat_Group_Member__c
                WHERE Conversation__c = :r.Conversation__c AND Is_Active__c = true AND User__c != :userId
                ORDER BY User__r.Full_Name__c
            ]) {
                // not part of the group when this message was sent
                Datetime first = m.First_Joined_Time__c != null ? m.First_Joined_Time__c : m.Joined_Time__c;
                if (first != null && first > sent) { continue; }
                if (m.Left_Time__c != null && m.Rejoined_Time__c != null
                    && sent > m.Left_Time__c && sent < m.Rejoined_Time__c) { continue; }

                Map<String, Object> row = new Map<String, Object>();
                row.put('userId', m.User__c);
                row.put('name', m.User__r.Full_Name__c);

                Datetime rd = readAt(m);
                Datetime dl = deliveredAt(m);
                if (rd >= sent) {
                    row.put('time', rd.getTime());
                    readBy.add(row);
                } else if (dl >= sent) {
                    row.put('time', dl.getTime());
                    deliveredTo.add(row);
                } else {
                    row.put('time', null);
                    pending.add(row);
                }
            }
        } else {
            List<Chat_User__c> u = [SELECT Full_Name__c FROM Chat_User__c WHERE Id = :r.Receiver__c LIMIT 1];
            Map<String, Object> row = new Map<String, Object>();
            row.put('userId', r.Receiver__c);
            row.put('name', u.isEmpty() ? 'User' : u[0].Full_Name__c);
            row.put('time', null);   // 1:1 receipts have no per-message time stored
            if (r.Is_Read__c == true) { readBy.add(row); }
            else if (r.Delivered__c == true) { deliveredTo.add(row); }
            else { pending.add(row); }
        }

        readBy.sort(new TimeDescSorter());
        deliveredTo.sort(new TimeDescSorter());

        Map<String, Object> res = new Map<String, Object>();
        res.put('isGroup', isGroup);
        res.put('sentTime', sent.getTime());
        res.put('text', r.Message__c);
        res.put('attachmentName', r.Attachment_Name__c);
        res.put('readBy', readBy);
        res.put('deliveredTo', deliveredTo);
        res.put('pending', pending);
        return res;
    }

    // newest first
    public class TimeDescSorter implements System.Comparator<Map<String, Object>> {
        public Integer compare(Map<String, Object> a, Map<String, Object> b) {
            Long x = (Long) a.get('time');
            Long y = (Long) b.get('time');
            if (x == y) { return 0; }
            if (x == null) { return 1; }
            if (y == null) { return -1; }
            return x > y ? -1 : 1;
        }
    }
}