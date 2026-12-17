public class Cue_MultiUserReportsEmail {

    public static String escapeXml(String s) {
        if(s == null) return '';
        return s.replace('&','&amp;').replace('<','&lt;').replace('>','&gt;').replace('"','&quot;').replace('\'','&apos;');
    }

    public static String buildWorksheetXml(String sheetName,List<List<String>> table) {
        List<String> parts = new List<String>();
        parts.add('<Worksheet ss:Name="' + escapeXml(sheetName) + '"><Table>');
        for(List<String> row : table) {
            parts.add('<Row>');
            for(String cell : row) parts.add('<Cell><Data ss:Type="String">' + escapeXml(cell) + '</Data></Cell>');
            parts.add('</Row>');
        }
        parts.add('</Table></Worksheet>');
        return String.join(parts,'');
    }

    public static String buildWorkbookXml(List<List<String>> userRows,List<List<String>> permissionRows,List<List<String>> groupRows) {
        List<String> parts = new List<String>();
        parts.add('<?xml version="1.0"?>');
        parts.add('<?mso-application progid="Excel.Sheet"?>');
        parts.add('<Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet" xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:x="urn:schemas-microsoft-com:office:excel" xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet">');
        parts.add(buildWorksheetXml('User Details',userRows));
        parts.add(buildWorksheetXml('Permission Sets',permissionRows));
        parts.add(buildWorksheetXml('Public Groups',groupRows));
        parts.add('</Workbook>');
        return String.join(parts,'');
    }

    public static void sendReport(List<List<String>> userRows,List<List<String>> permissionRows,List<List<String>> groupRows) {
        String workbookXml = buildWorkbookXml(userRows,permissionRows,groupRows);
        Messaging.EmailFileAttachment attachment = new Messaging.EmailFileAttachment();
        attachment.setFileName('Demo_Salesforce_User_Reports.xls');
        attachment.setContentType('application/vnd.ms-excel');
        attachment.setBody(Blob.valueOf(workbookXml));

        
        Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
        email.setToAddresses(new String[]{UserInfo.getUserEmail()});
        email.setSubject('User Details Salesforce Reports (1 Excel, 3 sheets)');
        email.setPlainTextBody('Hi,\n\nAttached is one Excel file with 3 sheets:\n1. User Details\n2. Permission Sets\n3. Public Groups');
        email.setFileAttachments(new Messaging.EmailFileAttachment[]{attachment});
        Messaging.sendEmail(new Messaging.SingleEmailMessage[]{email});
    }
}