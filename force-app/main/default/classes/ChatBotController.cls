public with sharing class ChatBotController { 
 
    public class UserWrapper { 
        @AuraEnabled public String name; 
        @AuraEnabled public String email; 
        @AuraEnabled public String password; 
    } 

    public class ReactionEntry {
        public String e;           // emoji
        public List<String> u;     // user ids who reacted
    }

        // ================= MULTI-ATTACHMENT SUPPORT =================
    public class AttachmentInfo {
        public String docId;
        public String name;
        public Integer size;
        public String type;   // Image | Video | File
    }

    public static final Integer MAX_ATTACHMENTS = 10;
    private static final Set<String> IMAGE_EXT = new Set<String>{ 'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp' };
    private static final Set<String> VIDEO_EXT = new Set<String>{ 'mp4', 'mov', 'webm', 'm4v' };

    private static String typeForExtension(String ext) {
        String e = String.isBlank(ext) ? '' : ext.toLowerCase();
        if (IMAGE_EXT.contains(e)) { return 'Image'; }
        if (VIDEO_EXT.contains(e)) { return 'Video'; }
        return 'File';
    }

    private static String key15(String s) {
        return (s != null && s.length() > 15) ? s.substring(0, 15) : s;
    }

    private static AttachmentInfo toInfo(ContentVersion cv) {
        AttachmentInfo a = new AttachmentInfo();
        a.docId = String.valueOf(cv.ContentDocumentId);
        String ext = cv.FileExtension == null ? '' : cv.FileExtension.toLowerCase();
        String nm = cv.Title == null ? 'file' : cv.Title;
        if (ext != '' && !nm.toLowerCase().endsWith('.' + ext)) { nm = nm + '.' + ext; }
        a.name = nm;
        a.size = cv.ContentSize;
        a.type = typeForExtension(ext);
        return a;
    }

    // Server-side truth for name/size/type. Only files uploaded by the running user are accepted.
    public static List<AttachmentInfo> buildInfos(List<Id> docIds) {
        Map<Id, ContentVersion> byDoc = new Map<Id, ContentVersion>();
        for (ContentVersion cv : [
            SELECT ContentDocumentId, Title, FileExtension, ContentSize
            FROM ContentVersion
            WHERE ContentDocumentId IN :docIds
            AND IsLatest = true
            AND CreatedById = :UserInfo.getUserId()
        ]) {
            byDoc.put(cv.ContentDocumentId, cv);
        }
        List<AttachmentInfo> out = new List<AttachmentInfo>();
        for (Id d : docIds) {
            if (byDoc.containsKey(d)) { out.add(toInfo(byDoc.get(d))); }
        }
        return out;
    }

    // primary fields + Extra_Attachments__c  ->  one ordered list
    private static List<AttachmentInfo> readAttachments(Chat_Room__c room) {
        List<AttachmentInfo> out = new List<AttachmentInfo>();
        if (room.Attachment_Id__c != null) {
            AttachmentInfo a = new AttachmentInfo();
            a.docId = String.valueOf(room.Attachment_Id__c);
            a.name = room.Attachment_Name__c;
            a.size = room.File_Size__c == null ? null : Integer.valueOf(room.File_Size__c);
            a.type = String.isBlank(room.Message_Type__c) ? 'File' : room.Message_Type__c;
            out.add(a);
        }
        if (String.isNotBlank(room.Extra_Attachments__c)) {
            try {
                out.addAll((List<AttachmentInfo>) JSON.deserialize(room.Extra_Attachments__c, List<AttachmentInfo>.class));
            } catch (Exception e) {
                System.debug('Extra_Attachments__c parse failed: ' + e.getMessage());
            }
        }
        return out;
    }

    // one ordered list -> primary fields + Extra_Attachments__c
    public static void applyAttachments(Chat_Room__c room, List<AttachmentInfo> infos) {
        if (infos == null || infos.isEmpty()) {
            room.Message_Type__c = 'Text';
            room.Attachment_Id__c = null;
            room.Attachment_Name__c = null;
            room.File_Size__c = null;
            room.Extra_Attachments__c = null;
            return;
        }
        AttachmentInfo first = infos[0];
        room.Message_Type__c = first.type;
        room.Attachment_Id__c = first.docId;
        room.Attachment_Name__c = first.name;
        room.File_Size__c = first.size;

        List<AttachmentInfo> extras = new List<AttachmentInfo>();
        for (Integer i = 1; i < infos.size(); i++) { extras.add(infos[i]); }
        room.Extra_Attachments__c = extras.isEmpty() ? null : JSON.serialize(extras);
    }

    public static String previewFor(List<AttachmentInfo> infos) {
        Integer images = 0;
        Integer videos = 0;
        for (AttachmentInfo a : infos) {
            if (a.type == 'Image') { images++; }
            else if (a.type == 'Video') { videos++; }
        }
        Integer total = infos.size();
        if (total == 1) {
            if (images == 1) { return '📷 Photo'; }
            if (videos == 1) { return '🎥 Video'; }
            return '📎 ' + infos[0].name;
        }
        if (images == total) { return '📷 ' + total + ' photos'; }
        if (videos == total) { return '🎥 ' + total + ' videos'; }
        return '📎 ' + total + ' attachments';
    }

    private static Set<Id> collectDocIds(List<Chat_Room__c> rooms) {
        Set<Id> ids = new Set<Id>();
        for (Chat_Room__c r : rooms) {
            for (AttachmentInfo a : readAttachments(r)) {
                if (String.isNotBlank(a.docId)) { ids.add(Id.valueOf(a.docId)); }
            }
        }
        return ids;
    }

    public static void linkDocsToRoom(Id roomId, List<AttachmentInfo> infos, Boolean allOrNone) {
        List<ContentDocumentLink> links = new List<ContentDocumentLink>();
        for (AttachmentInfo a : infos) {
            links.add(new ContentDocumentLink(
                ContentDocumentId = Id.valueOf(a.docId),
                LinkedEntityId = roomId,
                ShareType = 'V',
                Visibility = 'AllUsers'
            ));
        }
        if (!links.isEmpty()) { Database.insert(links, allOrNone); }
    }

    // Deletes a ContentDocument only when no OTHER chat message still links to it
    // (forwarded copies keep the file alive).
    private static void deleteOrphanedDocs(Set<Id> docIds, Id exceptRoomId) {
        if (docIds == null || docIds.isEmpty()) { return; }
        String roomPrefix = Chat_Room__c.SObjectType.getDescribe().getKeyPrefix();
        Set<Id> stillUsed = new Set<Id>();
        for (ContentDocumentLink l : [
            SELECT ContentDocumentId, LinkedEntityId
            FROM ContentDocumentLink
            WHERE ContentDocumentId IN :docIds
        ]) {
            if (l.LinkedEntityId == exceptRoomId) { continue; }
            if (String.valueOf(l.LinkedEntityId).startsWith(roomPrefix)) { stillUsed.add(l.ContentDocumentId); }
        }
        List<ContentDocument> toDelete = new List<ContentDocument>();
        for (Id d : docIds) {
            if (!stillUsed.contains(d)) { toDelete.add(new ContentDocument(Id = d)); }
        }
        if (!toDelete.isEmpty()) { Database.delete(toDelete, false); }
    }

    public static void fillEventAttachments(Chat_Message_Event__e evt, Chat_Room__c room) {
        evt.Message_Type__c = room.Message_Type__c;
        evt.Attachment_Id__c = room.Attachment_Id__c;
        evt.Attachment_Name__c = room.Attachment_Name__c;
        evt.File_Size__c = room.File_Size__c;
        evt.Extra_Attachments__c = room.Extra_Attachments__c;
    }

    // Step 1 of sending: upload ONE file, returns ContentDocumentId. Not visible to anyone until linked.
    @AuraEnabled
    public static String uploadChatFile(String base64Data, String fileName) {
        if (String.isBlank(base64Data) || String.isBlank(fileName)) {
            throw new AuraHandledException('INVALID_FILE');
        }
        ContentVersion cv = new ContentVersion();
        cv.Title = fileName;
        cv.PathOnClient = fileName;
        cv.VersionData = EncodingUtil.base64Decode(base64Data);
        insert cv;
        return String.valueOf([SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id LIMIT 1].ContentDocumentId);
    }

    // Cleanup when a send/edit fails after some files were already uploaded.
    @AuraEnabled
    public static void discardUploadedFiles(List<String> docIds) {
        if (docIds == null || docIds.isEmpty()) { return; }
        Set<Id> ids = new Set<Id>();
        for (String s : docIds) { ids.add(Id.valueOf(s)); }
        Set<Id> mine = new Set<Id>();
        for (ContentDocument d : [SELECT Id FROM ContentDocument WHERE Id IN :ids AND CreatedById = :UserInfo.getUserId()]) {
            mine.add(d.Id);
        }
        deleteOrphanedDocs(mine, null);
    }

    // Step 2: ONE message with N attachments. Returns  roomId|[attachments json]
    @AuraEnabled
    public static String sendAttachmentMessage(Id senderId, Id receiverId, String caption, List<String> docIds, String tempId, String replyData) {
        if (senderId == null || receiverId == null || docIds == null || docIds.isEmpty()) {
            throw new AuraHandledException('INVALID_DATA');
        }
        if (docIds.size() > MAX_ATTACHMENTS) {
            throw new AuraHandledException('TOO_MANY_ATTACHMENTS');
        }

        List<Id> ids = new List<Id>();
        for (String d : docIds) { ids.add(Id.valueOf(d)); }
        List<AttachmentInfo> infos = buildInfos(ids);
        if (infos.size() != ids.size()) {
            throw new AuraHandledException('INVALID_ATTACHMENT');
        }

        List<Chat_Conversation__c> conversations = [
            SELECT Id FROM Chat_Conversation__c
            WHERE (User_1__c = :senderId AND User_2__c = :receiverId)
            OR (User_1__c = :receiverId AND User_2__c = :senderId)
            LIMIT 1
        ];

        String preview = previewFor(infos);
        Chat_Conversation__c conversation;
        if (conversations.isEmpty()) {
            conversation = new Chat_Conversation__c(
                User_1__c = senderId,
                User_2__c = receiverId,
                Last_Message__c = preview,
                Last_Message_Time__c = System.now()
            );
            insert conversation;
        } else {
            conversation = conversations[0];
            conversation.Last_Message__c = preview;
            conversation.Last_Message_Time__c = System.now();
            update conversation;
        }

        Chat_Room__c room = new Chat_Room__c();
        room.Conversation__c = conversation.Id;
        room.Sender__c = senderId;
        room.Receiver__c = receiverId;
        room.Message__c = String.isBlank(caption) ? null : caption;
        room.Sent_Time__c = System.now();
        room.Receive_Time__c = null;
        room.Delivered__c = false;
        room.Is_Read__c = false;
        room.Reply_Data__c = replyData; 
        applyAttachments(room, infos);
        insert room;

        linkDocsToRoom(room.Id, infos, true);

        Chat_Message_Event__e evt = new Chat_Message_Event__e();
        evt.Temp_Id__c = tempId;
        evt.Chat_Room_Id__c = String.valueOf(room.Id);
        evt.Sender_Id__c = String.valueOf(senderId);
        evt.Receiver_Id__c = String.valueOf(receiverId);
        evt.Conversation_Id__c = String.valueOf(conversation.Id);
        evt.Message__c = room.Message__c;
        evt.Sent_Time__c = room.Sent_Time__c;
        evt.Delivered__c = room.Delivered__c;
        evt.Event_Type__c = 'NEW';
        evt.Reply_Data__c = replyData;
        fillEventAttachments(evt, room);
        EventBus.publish(evt);

        return String.valueOf(room.Id) + '|' + JSON.serialize(infos);
    }

    // Edit text + remove some existing attachments + add new (already uploaded) ones, in one save.
    // Returns  SUCCESS|[attachments json]   or a status code.
    @AuraEnabled
    public static String editMessageAttachments(
        Id messageId,
        Id loggedInUserId,
        String newMessage,
        List<String> removeDocIds,
        List<String> addDocIds
    ) {
        List<Chat_Room__c> rooms = [
            SELECT Id, Sender__c, Receiver__c, Message__c, Sent_Time__c, Is_Edited__c, Is_Deleted__c,
                Delivered__c, Message_Type__c, Attachment_Id__c, Attachment_Name__c, File_Size__c,
                Extra_Attachments__c, Conversation__c
            FROM Chat_Room__c
            WHERE Id = :messageId
            LIMIT 1
            FOR UPDATE
        ];
        if (rooms.isEmpty()) { return 'NOT_FOUND'; }

        Chat_Room__c room = rooms[0];
        if (room.Sender__c != loggedInUserId) { return 'NOT_ALLOWED'; }
        if (room.Is_Deleted__c == true) { return 'DELETED'; }

        Set<String> removeKeys = new Set<String>();
        if (removeDocIds != null) {
            for (String r : removeDocIds) { removeKeys.add(key15(r)); }
        }

        List<AttachmentInfo> kept = new List<AttachmentInfo>();
        Set<Id> removedIds = new Set<Id>();
        for (AttachmentInfo a : readAttachments(room)) {
            if (removeKeys.contains(key15(a.docId))) {
                removedIds.add(Id.valueOf(a.docId));
            } else {
                kept.add(a);
            }
        }

        List<AttachmentInfo> added = new List<AttachmentInfo>();
        if (addDocIds != null && !addDocIds.isEmpty()) {
            List<Id> addIds = new List<Id>();
            for (String d : addDocIds) { addIds.add(Id.valueOf(d)); }
            added = buildInfos(addIds);
            if (added.size() != addIds.size()) { return 'INVALID_ATTACHMENT'; }
        }

        kept.addAll(added);
        if (kept.size() > MAX_ATTACHMENTS) { return 'TOO_MANY'; }
        if (String.isBlank(newMessage) && kept.isEmpty()) { return 'EMPTY'; }

        applyAttachments(room, kept);
        room.Message__c = String.isBlank(newMessage) ? null : newMessage;
        room.Is_Edited__c = true;
        update room;

        linkDocsToRoom(room.Id, added, true);
        deleteOrphanedDocs(removedIds, room.Id);

        Chat_Message_Event__e evt = new Chat_Message_Event__e();
        evt.Chat_Room_Id__c = String.valueOf(room.Id);
        evt.Sender_Id__c = String.valueOf(room.Sender__c);
        evt.Message__c = room.Message__c;
        evt.Sent_Time__c = room.Sent_Time__c;
        evt.Delivered__c = room.Delivered__c;

        Boolean isGroup = room.Receiver__c == null && room.Conversation__c != null;
        evt.Receiver_Id__c = isGroup ? null : String.valueOf(room.Receiver__c);
        evt.Conversation_Id__c = isGroup ? String.valueOf(room.Conversation__c) : null;
        evt.Event_Type__c = isGroup ? 'GEDIT' : 'EDIT';
        fillEventAttachments(evt, room);
        EventBus.publish(evt);

        return 'SUCCESS|' + JSON.serialize(kept);
    }
 
    // LOGIN USER 
    // Checks whether the provided email/username and password are correct. If valid, returns the user's Id and Full Name. 
    @AuraEnabled    
    public static String doLogin(String email, String password) { 
 
        List<Chat_User__c> users = [ 
            SELECT Id,  
            Username__c, 
            Full_Name__c, 
            Email__c, 
            Phone_number__c, 
            Password__c 
        FROM Chat_User__c 
        WHERE Email__c = :email 
        OR Username__c = :email     
        LIMIT 1 
        ]; 
 
        if(users.isEmpty()){ 
            return 'INVALID'; 
        } 
 
        Chat_User__c user = users[0]; 
 
        if(user.Password__c == password){ 
            return 'SUCCESS:' + user.Id + ':' + user.Full_Name__c; 
        } 
        return 'INVALID'; 
    } 
 
    // Checks whether the given username or email is already registered in the system. 
    @AuraEnabled 
    public static String checkUser(String username,String email){ 
 
        List<Chat_User__c> users = [ 
            SELECT Id 
            FROM Chat_User__c 
            WHERE Email__c = :email 
               OR Username__c = :username 
            LIMIT 1 
        ]; 
 
        if(!users.isEmpty()){ 
            return 'USER_EXISTS'; 
        } 
        return 'SUCCESS'; 
    } 
 
    // Creates a new Chat_User__c record after checking that the username and email are not already registered. 
    @AuraEnabled 
    public static String registerUser( 
        String username, 
        String email, 
        String fullName, 
        String phone, 
        String password 
    ){ 
 
        List<Chat_User__c> users = [ 
            SELECT Id 
            FROM Chat_User__c 
            WHERE Email__c = :email 
            OR Username__c = :username 
            LIMIT 1 
        ]; 
 
        if(!users.isEmpty()){ 
            return 'USER_EXISTS'; 
        } 
 
        Chat_User__c user = new Chat_User__c(); 
        user.Username__c = username; 
        user.Email__c = email; 
        user.Full_Name__c = fullName; 
        user.Phone_number__c = phone; 
        user.Password__c = password; 
        user.Is_Verified__c = true; 
 
        insert user; 
        return 'SUCCESS:' + user.Id + ':' + user.Full_Name__c; 
    } 
 
    // Gets all users for the chat user list. 
    // Users with existing conversations are shown first and ordered 
    // according to the latest conversation message. 
    // Remaining users are shown alphabetically. 
    @AuraEnabled
    public static List<Chat_User__c> getUsers(Id loggedInUserId){ 
        // Conversations ordered by latest message 
        List<Chat_Conversation__c> conversations = [ 
            SELECT Id, 
                User_1__c, 
                User_2__c, 
                Last_Message_Time__c 
            FROM Chat_Conversation__c 
            WHERE User_1__c = :loggedInUserId 
            OR User_2__c = :loggedInUserId 
            ORDER BY Last_Message_Time__c DESC 
        ]; 
 
        List<Id> orderedUserIds = new List<Id>(); 
        for(Chat_Conversation__c con : conversations){ 
            Id otherUserId = 
                con.User_1__c == loggedInUserId ? 
                con.User_2__c : 
                con.User_1__c; 
            if(!orderedUserIds.contains(otherUserId)){ 
                orderedUserIds.add(otherUserId); 
            } 
        } 
 
        // Users with whom no conversation exists 
        List<Chat_User__c> remainingUsers = [ 
            SELECT Id, 
                Full_Name__c, 
                Email__c, 
                Username__c, 
                Online_Status__c, 
                Last_Seen__c 
            FROM Chat_User__c 
            WHERE Id != :loggedInUserId 
            AND Id NOT IN :orderedUserIds 
            ORDER BY Full_Name__c 
        ]; 
 
        if(!orderedUserIds.isEmpty()){ 
            Map<Id,Chat_User__c> userMap = new Map<Id,Chat_User__c>([ 
                SELECT Id, 
                    Full_Name__c, 
                    Email__c, 
                    Username__c, 
                    Online_Status__c, 
                    Last_Seen__c 
                FROM Chat_User__c 
                WHERE Id IN :orderedUserIds 
            ]); 
 
            List<Chat_User__c> finalUsers = new List<Chat_User__c>(); 
            for(Id uid : orderedUserIds){ 
                if(userMap.containsKey(uid)){ 
                    finalUsers.add(userMap.get(uid)); 
                } 
            } 
            finalUsers.addAll(remainingUsers); 
            return finalUsers; 
        } 
        return remainingUsers; 
    } 
 
    // Returns unread message count separately for each sender. 
    @AuraEnabled
    public static Map<Id,Integer> getUnreadCountsBySender(Id userId){ 
 
        Map<Id,Integer> result = new Map<Id,Integer>(); 
        for(AggregateResult ar : [ 
            SELECT Sender__c sender, 
                COUNT(Id) total 
            FROM Chat_Room__c 
            WHERE Receiver__c = :userId 
            AND Is_Read__c = false 
            AND Deleted_For_Receiver__c = false
            GROUP BY Sender__c 
        ]){ 
            result.put( 
                (Id)ar.get('sender'), 
                Integer.valueOf(ar.get('total')) 
            ); 
        } 
        return result; 
    } 
 
    // This method sends a normal text message. 
    // 
    // It performs the following operations: 
    // 1. Finds or creates a conversation. 
    // 2. Updates the conversation's last message. 
    // 3. Creates a Chat_Room__c message record. 
    // 4. Publishes a Platform Event so the receiver can 
    // 5. receive the message in real time. 
    private static void createTextMessage(Id senderId, Id receiverId, String message, String tempId, String replyData){

    List<Chat_Conversation__c> conversations = [
        SELECT Id
        FROM Chat_Conversation__c
        WHERE (User_1__c = :senderId AND User_2__c = :receiverId)
        OR (User_1__c = :receiverId AND User_2__c = :senderId)
        LIMIT 1
    ];

    Chat_Conversation__c conversation;
    if(conversations.isEmpty()){
        conversation = new Chat_Conversation__c(
            User_1__c = senderId,
            User_2__c = receiverId,
            Last_Message__c = message,
            Last_Message_Time__c = System.now()
        );
        insert conversation;
    }
    else{
        conversation = conversations[0];
        conversation.Last_Message__c = message;
        conversation.Last_Message_Time__c = System.now();
        update conversation;
    }

    Chat_Room__c room = new Chat_Room__c();
    room.Conversation__c = conversation.Id;
    room.Sender__c = senderId;
    room.Receiver__c = receiverId;
    room.Message__c = message;
    room.Sent_Time__c = System.now();
    room.Receive_Time__c = null;
    room.Delivered__c = false;
    room.Is_Read__c = false;
    room.Reply_Data__c = replyData;
    insert room;

    Chat_Message_Event__e evt = new Chat_Message_Event__e();
    evt.Temp_Id__c = tempId;
    evt.Chat_Room_Id__c = String.valueOf(room.Id);
    evt.Sender_Id__c = String.valueOf(senderId);
    evt.Receiver_Id__c = String.valueOf(receiverId);
    evt.Conversation_Id__c = String.valueOf(conversation.Id);
    evt.Message__c = room.Message__c;
    evt.Sent_Time__c = room.Sent_Time__c;
    evt.Delivered__c = room.Delivered__c;
    evt.Event_Type__c = 'NEW';
    evt.Reply_Data__c = replyData;
    EventBus.publish(evt);
}

@AuraEnabled
public static void sendMessage(Id senderId, Id receiverId, String message, String tempId){
    createTextMessage(senderId, receiverId, message, tempId, null);
}

@AuraEnabled
public static void sendReplyMessage(Id senderId, Id receiverId, String message, String tempId, String replyData){
    createTextMessage(senderId, receiverId, message, tempId, replyData);
}
 
    // This method marks messages as "Read". 
    @AuraEnabled 
    public static void markMessagesAsRead(Id loggedInUserId, Id selectedUserId){ 
 
        List<Chat_Room__c> messages = [ 
            SELECT Id, 
                Is_Read__c, 
                Receive_Time__c 
            FROM Chat_Room__c 
            WHERE Receiver__c = :loggedInUserId 
            AND Sender__c = :selectedUserId 
            AND Is_Read__c = false 
        ]; 
 
        for(Chat_Room__c msg : messages){ 
            msg.Is_Read__c = true; 
            Chat_Read_Event__e evt = new Chat_Read_Event__e(); 
            evt.Message_Id__c = String.valueOf(msg.Id); 
            evt.Reader_Id__c = String.valueOf(loggedInUserId); 
            EventBus.publish(evt); 
        } 
        update messages; 
    } 
 
    // This method retrieves the complete chat history between two users. 
    // Messages are sorted from oldest to newest. 
    @AuraEnabled 
    public static List<Chat_Room__c> getMessages(Id loggedInUserId, Id selectedUserId){ 
 
        return [ 
            SELECT Id, 
                CreatedDate, 
                Sender__c, 
                Receiver__c, 
                Message__c,  
                Sent_Time__c, 
                Receive_Time__c, 
                Delivered__c, 
                Is_Read__c, 
                Is_Edited__c, 
                Is_Deleted__c, 
                Message_Type__c, 
                Attachment_Id__c, 
                Attachment_Name__c,
                File_Size__c,
                Extra_Attachments__c,
                Reactions__c,
                Is_Pinned__c, 
                Reply_Data__c,
                Pinned_Time__c
            FROM Chat_Room__c 
            WHERE 
            (Sender__c = :loggedInUserId AND Receiver__c = :selectedUserId AND Deleted_For_Sender__c = false) 
            OR 
            (Sender__c = :selectedUserId AND Receiver__c = :loggedInUserId AND Deleted_For_Receiver__c = false)
            ORDER BY Sent_Time__c ASC 
        ]; 
    } 
 
    // This method changes the user's online/offline status. 
    @AuraEnabled 
    public static void updateOnlineStatus(Id userId, Boolean status){ 
 
        Chat_User__c user = [ 
            SELECT Id, 
                Online_Status__c, 
                Last_Seen__c 
            FROM Chat_User__c 
            WHERE Id=:userId 
            LIMIT 1 
        ]; 
 
        user.Online_Status__c = status; 
        if(!status){ 
            user.Last_Seen__c = System.now(); 
        } 
        update user; 
 
        Chat_Status_Event__e evt = new Chat_Status_Event__e(); 
        evt.User_Id__c = String.valueOf(userId); 
        evt.Is_Online__c = status; 
        EventBus.publish(evt); 
    } 
 
    // This method is used for the "User is typing..." feature. 
    @AuraEnabled 
    public static void sendTypingEvent( 
        Id senderId, 
        Id receiverId, 
        Boolean typing 
    ){ 
        Chat_Typing_Event__e evt = 
            new Chat_Typing_Event__e(); 
 
        evt.Sender_Id__c = String.valueOf(senderId); 
        evt.Receiver_Id__c = String.valueOf(receiverId); 
        evt.Is_Typing__c = typing; 
        EventBus.publish(evt); 
    } 
 
    // It can be used when the UI needs to notify the sender that a particular message has been viewed. 
    @AuraEnabled 
    public static void sendReadEvent( 
        Id messageId, 
        Id readerId 
    ){ 
        Chat_Read_Event__e evt = new Chat_Read_Event__e(); 
        evt.Message_Id__c = String.valueOf(messageId); 
        evt.Reader_Id__c = String.valueOf(readerId); 
        EventBus.publish(evt); 
    } 
 
    // This method returns the total number of unread messages received by a particular user. 
    @AuraEnabled(cacheable=true) 
    public static Integer getUnreadCount(Id userId){ 
 
        return [ 
            SELECT COUNT() 
            FROM Chat_Room__c 
            WHERE Receiver__c = :userId 
            AND Is_Read__c = false 
            AND Deleted_For_Receiver__c = false
        ]; 
    } 
 
    // This method searches for users by their Full Name. 
    // The logged-in user is excluded from the search results. 
    @AuraEnabled(cacheable=true) 
    public static List<Chat_User__c> searchUser(Id loggedInUserId, String keyword){ 
 
        keyword = String.isBlank(keyword) ? '' : keyword.trim(); 
        return [ 
            SELECT Id, 
                Full_Name__c, 
                Email__c, 
                Username__c, 
                Online_Status__c, 
                Last_Seen__c 
            FROM Chat_User__c 
            WHERE Id != :loggedInUserId 
            AND Full_Name__c LIKE :('%' + keyword + '%') 
            ORDER BY Full_Name__c 
        ]; 
    } 
 
    @AuraEnabled 
    public static void updateHeartbeat(Id userId){ 
 
        Chat_User__c user = new Chat_User__c( 
            Id = userId, 
            Last_Heartbeat__c = System.now(), 
            Online_Status__c = true 
        ); 
        update user; 
    } 
 
    // This method marks messages as "Delivered". 
    @AuraEnabled 
    public static void markMessagesDelivered(Id loggedInUserId, Id selectedUserId){ 
 
        List<Chat_Room__c> msgs = [ 
            SELECT Id, 
                   Delivered__c, 
                   Receive_Time__c 
            FROM Chat_Room__c 
            WHERE Receiver__c=:loggedInUserId 
            AND Sender__c=:selectedUserId 
            AND Delivered__c=false 
        ]; 
 
        for(Chat_Room__c msg : msgs){ 
            msg.Delivered__c=true; 
            Chat_Delivery_Event__e evt = new Chat_Delivery_Event__e(); 
            evt.Message_Id__c = String.valueOf(msg.Id); 
            EventBus.publish(evt); 
        } 
 
        if(!msgs.isEmpty()){ 
            update msgs; 
        } 
    } 
 
    // This method allows the original sender to edit their own message. 
    // It performs these checks: 
    // 1. Message cannot be blank. 
    // 2. Message must exist. 
    // 3. Only the original sender can edit it. 
    // @AuraEnabled
    // public static String editMessage(
    //     Id messageId,
    //     Id loggedInUserId,
    //     String newMessage,
    //     Boolean removeAttachment,
    //     String base64Data,
    //     String fileName,
    //     String contentType
    // ){

    //     List<Chat_Room__c> rooms = [

    //         SELECT Id, Sender__c, Receiver__c, Message__c, Sent_Time__c, Is_Edited__c, Delivered__c,
    //             Message_Type__c, Attachment_Id__c, Attachment_Name__c, File_Size__c
    //         FROM Chat_Room__c
    //         WHERE Id = :messageId
    //         LIMIT 1
    //     ];

    //     if(rooms.isEmpty()){
    //         return 'NOT_FOUND';
    //     }

    //     Chat_Room__c room = rooms[0];

    //     if(room.Sender__c != loggedInUserId){
    //         return 'NOT_ALLOWED';
    //     }

    //     Boolean hasNewFile = String.isNotBlank(base64Data);
    //     Boolean willKeepExistingAttachment = !removeAttachment && room.Attachment_Id__c != null;

    //     // Text pan blank, navi file pan nathi, ane existing attachment pan
    //     // remove/replace thai rahyu chhe — have kai j nahi bache.
    //     if(String.isBlank(newMessage) && !hasNewFile && !willKeepExistingAttachment){
    //         return 'EMPTY';
    //     }

    //     Id oldContentDocId = room.Attachment_Id__c;
    //     Id newContentDocId = null;

    //     if(hasNewFile){
    //         // A new file was picked during edit — this always REPLACES
    //         // whatever attachment (if any) was there before.
    //         Blob fileBlob = EncodingUtil.base64Decode(base64Data);
    //         Integer fileSizeBytes = fileBlob.size();

    //         ContentVersion cv = new ContentVersion();
    //         cv.Title = fileName;
    //         cv.PathOnClient = fileName;
    //         cv.VersionData = fileBlob;
    //         insert cv;

    //         cv = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id LIMIT 1];
    //         newContentDocId = cv.ContentDocumentId;

    //         insert new ContentDocumentLink(
    //             ContentDocumentId = newContentDocId,
    //             LinkedEntityId = room.Id,
    //             ShareType = 'V',
    //             Visibility = 'AllUsers'
    //         );

    //         String msgType;
    //         if(contentType != null && contentType.startsWithIgnoreCase('image/')){
    //             msgType = 'Image';
    //         } else if(contentType != null && contentType.startsWithIgnoreCase('video/')){
    //             msgType = 'Video';
    //         } else {
    //             msgType = 'File';
    //         }

    //         room.Message_Type__c = msgType;
    //         room.Attachment_Id__c = newContentDocId;
    //         room.Attachment_Name__c = fileName;
    //         room.File_Size__c = fileSizeBytes;
    //     }
    //     else if(removeAttachment == true && oldContentDocId != null){
    //         room.Attachment_Id__c = null;
    //         room.Attachment_Name__c = null;
    //         room.File_Size__c = null;
    //         room.Message_Type__c = 'Text';
    //     }

    //     room.Message__c = newMessage;
    //     room.Is_Edited__c = true;

    //     update room;

    //     // Cleanup: purani file delete karo taki storage waste na thay
    //     // (either explicit removal, or replaced by a new file)
    //     if(oldContentDocId != null && oldContentDocId != newContentDocId
    //         && (hasNewFile || removeAttachment == true)){
    //         List<ContentDocument> docsToDelete = [
    //             SELECT Id FROM ContentDocument WHERE Id = :oldContentDocId
    //         ];
    //         if(!docsToDelete.isEmpty()){
    //             delete docsToDelete;
    //         }
    //     }

    //     Chat_Message_Event__e evt = new Chat_Message_Event__e();

    //     evt.Chat_Room_Id__c = String.valueOf(room.Id);
    //     evt.Sender_Id__c = String.valueOf(room.Sender__c);
    //     evt.Receiver_Id__c = String.valueOf(room.Receiver__c);
    //     evt.Message__c = room.Message__c;
    //     evt.Sent_Time__c = room.Sent_Time__c;
    //     evt.Delivered__c = room.Delivered__c;
    //     evt.Event_Type__c = 'EDIT';
    //     evt.Message_Type__c = room.Message_Type__c;
    //     evt.Attachment_Id__c = room.Attachment_Id__c;
    //     evt.Attachment_Name__c = room.Attachment_Name__c;
    //     evt.File_Size__c = room.File_Size__c;

    //     EventBus.publish(evt);

    //     return hasNewFile
    //         ? 'SUCCESS:' + newContentDocId + ':' + room.Message_Type__c
    //         : 'SUCCESS';
    // }
 
    // This method allows the original sender to delete their own message. 
    @AuraEnabled
    public static String clearChat(
        Id loggedInUserId,
        Id selectedUserId
    ){
        try {

            if(loggedInUserId == null || selectedUserId == null){
                return 'INVALID_USERS';
            }

            // ============================================
            // DELETE ALL CHAT MESSAGES BETWEEN BOTH USERS
            // ============================================

            List<Chat_Room__c> messages = [
                SELECT Id
                FROM Chat_Room__c
                WHERE
                    (Sender__c = :loggedInUserId
                    AND Receiver__c = :selectedUserId)
                    OR
                    (Sender__c = :selectedUserId
                    AND Receiver__c = :loggedInUserId)
            ];

            System.debug('CLEAR CHAT MESSAGE COUNT: ' + messages.size());

            if(!messages.isEmpty()){
                delete messages;
            }


            // ============================================
            // DELETE ALL CONVERSATION RECORDS BETWEEN USERS
            // ============================================

            List<Chat_Conversation__c> conversations = [
                SELECT Id
                FROM Chat_Conversation__c
                WHERE
                    (User_1__c = :loggedInUserId
                    AND User_2__c = :selectedUserId)
                    OR
                    (User_1__c = :selectedUserId
                    AND User_2__c = :loggedInUserId)
            ];

            System.debug(
                'CLEAR CHAT CONVERSATION COUNT: ' +
                conversations.size()
            );

            if(!conversations.isEmpty()){
                delete conversations;
            }


            System.debug('CLEAR CHAT SUCCESS');

            return 'SUCCESS';

        } catch(Exception e){

            System.debug(
                'CLEAR CHAT ERROR: ' +
                e.getMessage()
            );

            System.debug(
                'CLEAR CHAT STACK: ' +
                e.getStackTraceString()
            );

            return 'ERROR: ' + e.getMessage();
        }
    }
    
    // This method sends an image or file as a chat message. 
    // @AuraEnabled 
    // public static String sendFileMessage( 
    //     Id senderId, 
    //     Id receiverId, 
    //     String base64Data, 
    //     String fileName, 
    //     String contentType, 
    //     String tempId, 
    //     String caption 
    // ){ 
    //     List<Chat_Conversation__c> conversations = [ 
    //         SELECT Id 
    //         FROM Chat_Conversation__c 
    //         WHERE (User_1__c = :senderId AND User_2__c = :receiverId) 
    //         OR (User_1__c = :receiverId AND User_2__c = :senderId) 
    //         LIMIT 1 
    //     ]; 
 
    //     String msgType;
    //     String previewText;
    //     if(contentType != null && contentType.startsWithIgnoreCase('image/')){
    //         msgType = 'Image';
    //         previewText = '📷 Photo';
    //     } else if(contentType != null && contentType.startsWithIgnoreCase('video/')){
    //         msgType = 'Video';
    //         previewText = '🎥 Video';
    //     } else {
    //         msgType = 'File';
    //         previewText = '📎 ' + fileName;
    //     }
 
    //     Chat_Conversation__c conversation; 
    //     if(conversations.isEmpty()){ 
    //         conversation = new Chat_Conversation__c( 
    //             User_1__c = senderId, 
    //             User_2__c = receiverId, 
    //             Last_Message__c = previewText, 
    //             Last_Message_Time__c = System.now() 
    //         ); 
    //         insert conversation; 
    //     } else { 
    //         conversation = conversations[0]; 
    //         conversation.Last_Message__c = previewText; 
    //         conversation.Last_Message_Time__c = System.now(); 
    //         update conversation; 
    //     } 
        
    //     Blob fileBlob = EncodingUtil.base64Decode(base64Data);
    //     Integer fileSizeBytes = fileBlob.size();

    //     ContentVersion cv = new ContentVersion(); 
    //     cv.Title = fileName; 
    //     cv.PathOnClient = fileName; 
    //     cv.VersionData = fileBlob; 
    //     insert cv; 
 
    //     cv = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id LIMIT 1]; 
 
    //     Chat_Room__c room = new Chat_Room__c(); 
    //     room.Conversation__c = conversation.Id; 
    //     room.Sender__c = senderId; 
    //     room.Receiver__c = receiverId; 
    //     room.Message__c = caption; 
    //     room.Message_Type__c = msgType; 
    //     room.Attachment_Id__c = cv.ContentDocumentId; 
    //     room.Attachment_Name__c = fileName; 
    //     room.File_Size__c = fileSizeBytes; 
    //     room.Sent_Time__c = System.now(); 
    //     room.Receive_Time__c = null; 
    //     room.Delivered__c = false; 
    //     room.Is_Read__c = false; 
    //     insert room; 
 
    //     insert new ContentDocumentLink( 
    //         ContentDocumentId = cv.ContentDocumentId, 
    //         LinkedEntityId = room.Id, 
    //         ShareType = 'V', 
    //         Visibility = 'AllUsers' 
    //     ); 
 
    //     Chat_Message_Event__e evt = new Chat_Message_Event__e(); 
    //     evt.Temp_Id__c          = tempId; 
    //     evt.Chat_Room_Id__c     = String.valueOf(room.Id); 
    //     evt.Sender_Id__c        = String.valueOf(senderId); 
    //     evt.Receiver_Id__c      = String.valueOf(receiverId); 
    //     evt.Conversation_Id__c  = String.valueOf(conversation.Id); 
    //     evt.Message__c          = room.Message__c; 
    //     evt.Sent_Time__c        = room.Sent_Time__c; 
    //     evt.Delivered__c        = room.Delivered__c; 
    //     evt.Message_Type__c     = msgType; 
    //     evt.Attachment_Id__c    = cv.ContentDocumentId; 
    //     evt.Attachment_Name__c  = fileName; 
    //     evt.File_Size__c        = fileSizeBytes;
    //     evt.Event_Type__c       = 'NEW'; 
    //     EventBus.publish(evt); 
 
    //     return room.Id + ':' + cv.ContentDocumentId + ':' + msgType; 
    // } 

    // Reads text-based file content directly from ContentVersion (avoids client-side
    // fetch() to the download URL, which hits a cross-domain redirect and fails CORS).
    @AuraEnabled
    public static String getTextFileContent(Id contentDocumentId){
        try {
            List<ContentVersion> cvs = [
                SELECT VersionData
                FROM ContentVersion
                WHERE ContentDocumentId = :contentDocumentId
                AND IsLatest = true
                LIMIT 1
            ];

            if(cvs.isEmpty()){
                return null;
            }

            Blob data = cvs[0].VersionData;

            // Safety cap — heap/UI ne bachavva mate 2MB thi vadhu text preview nathi karta
            if(data.size() > 2 * 1024 * 1024){
                return null;
            }

            return data.toString();
        } catch(Exception e){
            // Binary/bad-encoding file hoy to toString() throw kari shake — silently
            // null return karo, front-end automatically "Preview not available" par jashe
            return null;
        }
    }

    // Reads binary file content (PDF etc.) as base64 directly from ContentVersion,
    // so the client can build a blob: URL instead of hitting the download servlet
    // URL, which forces Content-Disposition: attachment and breaks iframe preview.
    @AuraEnabled
    public static String getFileBase64(Id contentDocumentId){
        try {
            List<ContentVersion> cvs = [
                SELECT VersionData
                FROM ContentVersion
                WHERE ContentDocumentId = :contentDocumentId
                AND IsLatest = true
                LIMIT 1
            ];

            if(cvs.isEmpty()){
                return null;
            }

            Blob data = cvs[0].VersionData;

            // Safety cap — Apex sync heap limit is 6MB; base64 + Blob together
            // roughly 2.3x the raw file size, so stay well under that.
            if(data.size() > 3 * 1024 * 1024){
                return null;
            }

            return EncodingUtil.base64Encode(data);
        } catch(Exception e){
            return null;
        }
    }

    // Creates (or reuses) a public distribution link for a ContentDocument so
    // external services (Google Docs Viewer) can fetch it without Salesforce auth.
    // PDs is scoped to this single file only — not the whole org/object.
    @AuraEnabled
    public static String getPublicFileUrl(Id contentDocumentId){
        try {
            List<ContentVersion> cvs = [
                SELECT Id, ContentDocumentId
                FROM ContentVersion
                WHERE ContentDocumentId = :contentDocumentId
                AND IsLatest = true
                LIMIT 1
            ];

            if(cvs.isEmpty()){
                return null;
            }

            Id latestVersionId = cvs[0].Id;

            // Reuse an existing distribution if one was already created for this file,
            // instead of creating a new one every time the file is opened.
            List<ContentDistribution> existing = [
                SELECT Id, ContentDownloadUrl, DistributionPublicUrl
                FROM ContentDistribution
                WHERE ContentVersionId = :latestVersionId
                LIMIT 1
            ];

            ContentDistribution cd;
            if(!existing.isEmpty()){
                cd = existing[0];
            } else {
                cd = new ContentDistribution();
                cd.Name = 'ChatFilePreview-' + contentDocumentId;
                cd.ContentVersionId = latestVersionId;
                cd.PreferencesAllowViewInBrowser = true;
                cd.PreferencesAllowOriginalDownload = true;
                cd.PreferencesPasswordRequired = false;
                insert cd;

                // ContentDownloadUrl is only populated after insert completes async-side;
                // re-query to get it.
                cd = [
                    SELECT Id, ContentDownloadUrl, DistributionPublicUrl
                    FROM ContentDistribution
                    WHERE Id = :cd.Id
                    LIMIT 1
                ];
            }

            return cd.ContentDownloadUrl != null ? cd.ContentDownloadUrl : cd.DistributionPublicUrl;
        } catch(Exception e){
            System.debug('getPublicFileUrl failed: ' + e.getMessage());

            return null;
        }
    }
   
        @AuraEnabled
    public static String deleteEntireChat(Id loggedInUserId, Id selectedUserId){
        try {
            if(loggedInUserId == null || selectedUserId == null){
                return 'INVALID_USERS';
            }

            if (selectedUserId.getSobjectType() == Chat_Conversation__c.SObjectType) {
                ChatGroupController.clearGroupChatForUser(selectedUserId, loggedInUserId);
                return 'SUCCESS';
            }

            List<Chat_Room__c> messages = [
                SELECT Id, Sender__c, Receiver__c, Deleted_For_Sender__c, Deleted_For_Receiver__c,
                    Message_Type__c, Attachment_Id__c, Attachment_Name__c, File_Size__c, Extra_Attachments__c
                FROM Chat_Room__c
                WHERE (Sender__c = :loggedInUserId AND Receiver__c = :selectedUserId)
                OR (Sender__c = :selectedUserId AND Receiver__c = :loggedInUserId)
            ];

            List<Chat_Room__c> toUpdate = new List<Chat_Room__c>();
            List<Chat_Room__c> toDelete = new List<Chat_Room__c>();

            for(Chat_Room__c m : messages){
                if(m.Sender__c == loggedInUserId){ m.Deleted_For_Sender__c = true; }
                else { m.Deleted_For_Receiver__c = true; }

                if(m.Deleted_For_Sender__c && m.Deleted_For_Receiver__c){
                    toDelete.add(m);
                } else {
                    toUpdate.add(m);
                }
            }

            if(!toUpdate.isEmpty()){ update toUpdate; }
            if(!toDelete.isEmpty()){
                Set<Id> docIds = collectDocIds(toDelete);
                delete toDelete;
                deleteOrphanedDocs(docIds, null);
            }

            // Conversation record ne delete na karo: B ni user list ordering ane
            // B ni chat history intact rehvi joiye.
            return 'SUCCESS';

        } catch(Exception e){
            return 'ERROR: ' + e.getMessage();
        }
    }

    @AuraEnabled
    public static String deleteMessage(Id messageId, Id loggedInUserId) {

        List<Chat_Room__c> rooms = [
            SELECT Id, Sender__c, Receiver__c, Message__c, Sent_Time__c, Delivered__c, CreatedDate,
                Is_Deleted__c, Message_Type__c, Attachment_Id__c, Attachment_Name__c, File_Size__c,
                Extra_Attachments__c, Conversation__c
            FROM Chat_Room__c
            WHERE Id = :messageId
            LIMIT 1
        ];

        if (rooms.isEmpty()) { return 'NOT_FOUND'; }

        Chat_Room__c room = rooms[0];

        if (room.Sender__c != loggedInUserId) { return 'NOT_ALLOWED'; }
        if (room.Is_Deleted__c == true) { return 'SUCCESS'; }

        // Only messages sent TODAY (in the running user's timezone)
        DateTime sentTime = room.Sent_Time__c != null ? room.Sent_Time__c : room.CreatedDate;
        if (sentTime.format('yyyy-MM-dd') != System.now().format('yyyy-MM-dd')) {
            return 'NOT_TODAY';
        }

        Id senderId = room.Sender__c;
        Id receiverId = room.Receiver__c;
        Set<Id> docIds = collectDocIds(new List<Chat_Room__c>{ room });

        // DO NOT DELETE THE RECORD
        room.Is_Deleted__c = true;
        room.Message__c = null;
        room.Attachment_Id__c = null;
        room.Attachment_Name__c = null;
        room.File_Size__c = null;
        room.Extra_Attachments__c = null;
        room.Reactions__c = null;
        room.Is_Pinned__c = false;
        room.Pinned_Time__c = null;

        update room;
        deleteOrphanedDocs(docIds, room.Id);

        Chat_Message_Event__e evt = new Chat_Message_Event__e();
        evt.Chat_Room_Id__c = String.valueOf(room.Id);
        evt.Sender_Id__c = String.valueOf(senderId);
        Boolean isGroup = receiverId == null && room.Conversation__c != null;
        evt.Receiver_Id__c = isGroup ? null : String.valueOf(receiverId);
        evt.Conversation_Id__c = isGroup ? String.valueOf(room.Conversation__c) : null;
        evt.Event_Type__c = isGroup ? 'GDELETE' : 'DELETE';
        EventBus.publish(evt);

        return 'SUCCESS';
    }

    @AuraEnabled
    public static String deleteMessages(List<Id> messageIds, Id loggedInUserId) {
        try {
            if (messageIds == null || messageIds.isEmpty() || loggedInUserId == null) {
                return 'INVALID_DATA';
            }
            Set<Id> myGroups = ChatGroupController.activeGroupIds(loggedInUserId);
            String uid = String.valueOf(loggedInUserId);

            List<Chat_Room__c> messages = [
                SELECT Id, Sender__c, Receiver__c, Conversation__c, Deleted_For__c,
                    Deleted_For_Sender__c, Deleted_For_Receiver__c,
                    Message_Type__c, Attachment_Id__c, Attachment_Name__c, File_Size__c, Extra_Attachments__c
                FROM Chat_Room__c
                WHERE Id IN :messageIds
                AND (Sender__c = :loggedInUserId OR Receiver__c = :loggedInUserId OR Conversation__c IN :myGroups)
            ];
            if (messages.isEmpty()) { return 'NOT_FOUND'; }

            List<Chat_Room__c> toUpdate = new List<Chat_Room__c>();
            List<Chat_Room__c> toDelete = new List<Chat_Room__c>();

            for (Chat_Room__c m : messages) {
                // group message: hide it for this user only
                if (m.Receiver__c == null && myGroups.contains(m.Conversation__c)) {
                    String cur = m.Deleted_For__c == null ? '' : m.Deleted_For__c;
                    if (!cur.contains(uid)) { m.Deleted_For__c = cur == '' ? uid : cur + ',' + uid; }
                    toUpdate.add(m);
                    continue;
                }
                if (m.Sender__c == loggedInUserId) { m.Deleted_For_Sender__c = true; }
                if (m.Receiver__c == loggedInUserId) { m.Deleted_For_Receiver__c = true; }

                if (m.Deleted_For_Sender__c == true && m.Deleted_For_Receiver__c == true) {
                    toDelete.add(m);
                } else {
                    toUpdate.add(m);
                }
            }

            if (!toUpdate.isEmpty()) { update toUpdate; }
            if (!toDelete.isEmpty()) {
                Set<Id> docIds = collectDocIds(toDelete);
                delete toDelete;
                deleteOrphanedDocs(docIds, null);
            }
            return 'SUCCESS';
        } catch (Exception e) {
            System.debug('BULK DELETE ERROR: ' + e.getMessage());
            return 'ERROR: ' + e.getMessage();
        }
    }

    @AuraEnabled
    public static String forwardMessage(String senderId, String receiverId, String messageId, String tempId) {
        try {
            List<Chat_Room__c> src = [
                SELECT Id, Sender__c, Receiver__c, Message__c, Message_Type__c,
                    Attachment_Id__c, Attachment_Name__c, File_Size__c, Extra_Attachments__c, Is_Deleted__c, Conversation__c
                FROM Chat_Room__c WHERE Id = :messageId LIMIT 1];
            if (src.isEmpty()) { return 'NOT_FOUND'; }
            Chat_Room__c o = src[0];
            if (o.Is_Deleted__c == true) { return 'DELETED'; }

            if (!canAccess(o, Id.valueOf(senderId))) { return 'NOT_ALLOWED'; }

            Chat_Room__c n = new Chat_Room__c(
                Sender__c = senderId,
                Receiver__c = receiverId,
                Message__c = o.Message__c,
                Message_Type__c = o.Message_Type__c,
                Attachment_Id__c = o.Attachment_Id__c,
                Attachment_Name__c = o.Attachment_Name__c,
                File_Size__c = o.File_Size__c,
                Extra_Attachments__c = o.Extra_Attachments__c,
                Sent_Time__c = System.now(),
                Is_Read__c = false,
                Is_Deleted__c = false);
            insert n;

            // Link every file to the forwarded copy so it survives if the original is deleted
            linkDocsToRoom(n.Id, readAttachments(o), false);

            Chat_Message_Event__e evt = new Chat_Message_Event__e(
                Sender_Id__c = senderId,
                Receiver_Id__c = receiverId,
                Chat_Room_Id__c = n.Id,
                Temp_Id__c = tempId,
                Message__c = n.Message__c,
                Message_Type__c = n.Message_Type__c,
                Attachment_Id__c = n.Attachment_Id__c,
                Attachment_Name__c = n.Attachment_Name__c,
                File_Size__c = n.File_Size__c,
                Extra_Attachments__c = n.Extra_Attachments__c,
                Sent_Time__c = n.Sent_Time__c,
                Event_Type__c = 'NEW');
            EventBus.publish(evt);

            return n.Id + ':' + (n.Attachment_Id__c == null ? '' : n.Attachment_Id__c) + ':' + n.Message_Type__c;
        } catch (Exception e) {
            System.debug('forwardMessage ERROR: ' + e.getMessage() + ' | ' + e.getStackTraceString());
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static String reactToMessage(Id messageId, Id loggedInUserId, String emoji) {
        try {
            if (messageId == null || loggedInUserId == null
                || String.isBlank(emoji) || emoji.length() > 16) {
                return 'INVALID_DATA';
            }

            // FOR UPDATE locks the row so two simultaneous reactions don't overwrite each other
            List<Chat_Room__c> rooms = [
                SELECT Id, Sender__c, Receiver__c, Conversation__c, Is_Deleted__c, Reactions__c
                FROM Chat_Room__c
                WHERE Id = :messageId
                LIMIT 1
                FOR UPDATE
            ];
            if (rooms.isEmpty()) { return 'NOT_FOUND'; }

            Chat_Room__c room = rooms[0];
             if (room.Is_Deleted__c == true) { return 'DELETED'; }
            if (!canAccess(room, loggedInUserId)) { return 'NOT_ALLOWED'; }

            List<ReactionEntry> entries = String.isBlank(room.Reactions__c)
                ? new List<ReactionEntry>()
                : (List<ReactionEntry>) JSON.deserialize(room.Reactions__c, List<ReactionEntry>.class);

            String uid = String.valueOf(loggedInUserId);

            Integer idx = -1;
            for (Integer i = 0; i < entries.size(); i++) {
                if (entries[i].e == emoji) { idx = i; break; }
            }

            if (idx == -1) {
                ReactionEntry en = new ReactionEntry();
                en.e = emoji;
                en.u = new List<String>{ uid };
                entries.add(en);
            } else {
                Integer pos = entries[idx].u.indexOf(uid);
                if (pos == -1) {
                    entries[idx].u.add(uid);
                } else {
                    entries[idx].u.remove(pos);
                    if (entries[idx].u.isEmpty()) { entries.remove(idx); }
                }
            }

            room.Reactions__c = entries.isEmpty() ? null : JSON.serialize(entries);
            update room;

            Id otherUserId = (room.Sender__c == loggedInUserId) ? room.Receiver__c : room.Sender__c;

            Boolean isGroup = room.Receiver__c == null && room.Conversation__c != null;
            Chat_Message_Event__e evt = new Chat_Message_Event__e();
            evt.Chat_Room_Id__c = String.valueOf(room.Id);
            evt.Sender_Id__c    = uid;
            evt.Receiver_Id__c  = isGroup ? null : String.valueOf(otherUserId);
            evt.Conversation_Id__c = isGroup ? String.valueOf(room.Conversation__c) : null;
            evt.Message__c      = emoji;
            evt.Event_Type__c   = isGroup ? 'GREACTION' : 'REACTION';
            EventBus.publish(evt);
            String reactionsJson = room.Reactions__c == null ? '' : room.Reactions__c;
            return 'SUCCESS|' + reactionsJson;

        } catch (Exception e) {
            System.debug('reactToMessage ERROR: ' + e.getMessage());
            return 'ERROR: ' + e.getMessage();
        }
    }

    private static Map<String, String> loadFile(String docId, Integer maxBytes) {
        List<ContentVersion> cvs = [
            SELECT Title, FileExtension, ContentSize, VersionData
            FROM ContentVersion
            WHERE ContentDocumentId = :docId AND IsLatest = true
            LIMIT 1];
        if (cvs.isEmpty()) { throw new AuraHandledException('File not found'); }
        ContentVersion cv = cvs[0];
        if (cv.ContentSize > maxBytes) {
            throw new AuraHandledException('File is too large to copy (' + cv.ContentSize + ' bytes)');
        }

        String ext = cv.FileExtension == null ? '' : cv.FileExtension.toLowerCase();

        String name = cv.Title;
        if (ext != '' && !name.toLowerCase().endsWith('.' + ext)) { name = name + '.' + ext; }

        Map<String, String> r = new Map<String, String>();
        r.put('base64', EncodingUtil.base64Encode(cv.VersionData));
        r.put('mime', mimeFor(ext));
        r.put('name', name);
        return r;
    }

    private static String mimeFor(String ext) {
        Map<String, String> m = new Map<String, String>{
            'png'  => 'image/png',
            'jpg'  => 'image/jpeg',
            'jpeg' => 'image/jpeg',
            'gif'  => 'image/gif',
            'webp' => 'image/webp',
            'bmp'  => 'image/bmp',
            'mp4'  => 'video/mp4',
            'm4v'  => 'video/mp4',
            'mov'  => 'video/quicktime',
            'webm' => 'video/webm',
            'pdf'  => 'application/pdf',
            'txt'  => 'text/plain',
            'csv'  => 'text/csv',
            'doc'  => 'application/msword',
            'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            'xls'  => 'application/vnd.ms-excel',
            'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            'ppt'  => 'application/vnd.ms-powerpoint',
            'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
            'zip'  => 'application/zip'
        };
        return m.containsKey(ext) ? m.get(ext) : 'application/octet-stream';
    }

    @AuraEnabled
    public static Map<String, String> getImageData(String docId, String loggedInUserId) {
        try { return loadFile(docId, 3000000); }
        catch (Exception e) {
            System.debug('getImageData ERROR: ' + e.getMessage() + ' | ' + e.getStackTraceString());
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static Map<String, String> getFileData(String docId, String loggedInUserId) {
        try { return loadFile(docId, 3000000); }
        catch (Exception e) {
            System.debug('getFileData ERROR: ' + e.getMessage() + ' | ' + e.getStackTraceString());
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static String setPinState(Id messageId, Id loggedInUserId, Boolean pin) {
        List<Chat_Room__c> rooms = [
            SELECT Id, Sender__c, Receiver__c, Conversation__c, Is_Deleted__c
            FROM Chat_Room__c WHERE Id = :messageId LIMIT 1
        ];
        if (rooms.isEmpty()) { return 'NOT_FOUND'; }

        Chat_Room__c r = rooms[0];
        if (!canAccess(r, loggedInUserId)) { return 'NOT_ALLOWED'; }
        if (r.Is_Deleted__c == true) { return 'DELETED'; }

        r.Is_Pinned__c = pin;
        r.Pinned_Time__c = pin ? System.now() : null;
        update r;
        return 'SUCCESS';
    }

    @AuraEnabled
    public static List<Chat_Room__c> fetchPinnedMessages(Id userId, Id otherUserId) {
        if (otherUserId != null && otherUserId.getSobjectType() == Chat_Conversation__c.SObjectType) {
            if (!ChatGroupController.isActiveMember(otherUserId, userId)) { return new List<Chat_Room__c>(); }
            return [
                SELECT Id, Is_Pinned__c, Pinned_Time__c FROM Chat_Room__c
                WHERE Is_Pinned__c = true AND Is_Deleted__c = false AND Conversation__c = :otherUserId
                LIMIT 200
            ];
        }
        return [
            SELECT Id, Is_Pinned__c, Pinned_Time__c
            FROM Chat_Room__c
            WHERE Is_Pinned__c = true
            AND Is_Deleted__c = false
            AND ((Sender__c = :userId AND Receiver__c = :otherUserId AND Deleted_For_Sender__c = false)
                OR (Sender__c = :otherUserId AND Receiver__c = :userId AND Deleted_For_Receiver__c = false))
            LIMIT 200
        ];
    }

        // ===== GROUP CHAT: delegators for the Aura components bound to this controller =====
    @AuraEnabled
    public static List<Map<String, Object>> getMyGroups(Id userId) {
        return ChatGroupController.getMyGroups(userId);
    }

    @AuraEnabled
    public static List<Chat_Room__c> getGroupMessages(Id groupId, Id userId) {
        return ChatGroupController.getGroupMessages(groupId, userId);
    }

    @AuraEnabled
    public static void markGroupRead(Id groupId, Id userId) {
        ChatGroupController.markGroupRead(groupId, userId);
    }

        @AuraEnabled
    public static void markGroupDelivered(Id groupId, Id userId) {
        ChatGroupController.markGroupDelivered(groupId, userId);
    }

    @AuraEnabled
    public static void markAllGroupsDelivered(Id userId) {
        ChatGroupController.markAllGroupsDelivered(userId);
    }

    @AuraEnabled
    public static Map<String, Object> getGroupReceipts(Id groupId, Id userId) {
        return ChatGroupController.getGroupReceipts(groupId, userId);
    }

    @AuraEnabled
    public static void sendGroupMessage(Id senderId, Id groupId, String message, String tempId, String replyData) {
        ChatGroupController.sendGroupMessage(senderId, groupId, message, tempId, replyData);
    }

    @AuraEnabled
    public static String sendGroupAttachmentMessage(Id senderId, Id groupId, String caption, List<String> docIds, String tempId, String replyData) {
        ChatGroupController.requireMember(groupId, senderId);
        if (docIds == null || docIds.isEmpty()) { throw new AuraHandledException('INVALID_DATA'); }
        if (docIds.size() > MAX_ATTACHMENTS) { throw new AuraHandledException('TOO_MANY_ATTACHMENTS'); }

        List<Id> ids = new List<Id>();
        for (String d : docIds) { ids.add(Id.valueOf(d)); }
        List<AttachmentInfo> infos = buildInfos(ids);
        if (infos.size() != ids.size()) { throw new AuraHandledException('INVALID_ATTACHMENT'); }

        Datetime now = System.now();
        Chat_Room__c room = new Chat_Room__c(
            Conversation__c = groupId, Sender__c = senderId,
            Message__c = String.isBlank(caption) ? null : caption,
            Sent_Time__c = now, Delivered__c = false, Is_Read__c = false
        );
        applyAttachments(room, infos);
        insert room;
        linkDocsToRoom(room.Id, infos, true);
        ChatGroupController.touchConversation(groupId, previewFor(infos), now);

        Chat_Message_Event__e evt = ChatGroupController.baseEvent(room, 'GNEW', tempId);
        fillEventAttachments(evt, room);
        EventBus.publish(evt);
        return String.valueOf(room.Id) + '|' + JSON.serialize(infos);
    }

    // sender / receiver of a 1:1 message, or an active member of the group for group messages
    private static Boolean canAccess(Chat_Room__c r, Id userId) {
        if (r.Sender__c == userId || r.Receiver__c == userId) { return true; }
        return r.Receiver__c == null && r.Conversation__c != null
            && ChatGroupController.isActiveMember(r.Conversation__c, userId);
    }

    @AuraEnabled
    public static List<String> getGroupMemberIds(Id groupId, Id userId) {
        ChatGroupController.requireMember(groupId, userId);
        List<String> ids = new List<String>();
        for (Chat_Group_Member__c m : [
            SELECT User__c
            FROM Chat_Group_Member__c
            WHERE Conversation__c = :groupId AND Is_Active__c = true
        ]) {
            ids.add(String.valueOf(m.User__c));
        }
        return ids;
        }

    @AuraEnabled
        public static Map<String, Long> getLastMessageTimes(Id userId, List<Id> groupIds) {
            Set<Id> groups = new Set<Id>(groupIds == null ? new List<Id>() : groupIds);
            Map<String, Long> result = new Map<String, Long>();

            for (Chat_Conversation__c c : [
                SELECT Id, User_1__c, User_2__c, Last_Message_Time__c
                FROM Chat_Conversation__c
                WHERE (User_1__c = :userId OR User_2__c = :userId OR Id IN :groups)
                AND Last_Message_Time__c != null
            ]) {
                String key = groups.contains(c.Id)
                    ? String.valueOf(c.Id)                                              // group: its own id
                    : String.valueOf(c.User_1__c == userId ? c.User_2__c : c.User_1__c); // 1:1: the other user
                Long t = c.Last_Message_Time__c.getTime();
                if (!result.containsKey(key) || result.get(key) < t) { result.put(key, t); }
            }
            return result;
        }


}