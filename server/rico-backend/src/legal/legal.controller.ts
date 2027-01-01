import { Controller, Get, Header, Res } from '@nestjs/common';
import { Response } from 'express';
import { deleteAccountHtml, privacyHtml, termsHtml } from './legal.html';

/**
 * الصفحتان القانونيتان، مُصيَّرتان على الخادم.
 *
 * كانتا مسارَي SPA ترجعان index.html، فلا يرى زاحف المتجر غير قشرة فارغة.
 * الآن ترجعان HTML مكتملاً بالنص — وهذا ما يفحصه مراجع Google Play حين
 * يجلب رابط سياسة الخصوصية من بطاقة التطبيق.
 *
 * تُسجَّل LegalModule قبل SpaModule في app.module.ts، فتسبق مساراتُها
 * مساراتِ القشرة.
 */
@Controller()
export class LegalController {
  @Get('privacy')
  @Header('Content-Type', 'text/html; charset=utf-8')
  // ساعة للمتصفح، ويوم لطبقة الحافة: النص يتغيّر نادراً، ويجب أن يصل
  // المراجعَ فوراً لا من ذاكرة قديمة.
  @Header('Cache-Control', 'public, max-age=3600, s-maxage=86400')
  privacy(@Res() res: Response) {
    res.send(privacyHtml());
  }

  @Get('terms')
  @Header('Content-Type', 'text/html; charset=utf-8')
  @Header('Cache-Control', 'public, max-age=3600, s-maxage=86400')
  terms(@Res() res: Response) {
    res.send(termsHtml());
  }

  // يُدرَج في حقل «Account deletion» بـ Play Console. Google تشترط رابطاً
  // عامّاً يصفه المراجع بلا تثبيت التطبيق ولا تسجيل دخول — الحذف داخل
  // التطبيق وحده لا يكفي للشرط ولو كان ينفّذ فوراً.
  @Get('delete-account')
  @Header('Content-Type', 'text/html; charset=utf-8')
  @Header('Cache-Control', 'public, max-age=3600, s-maxage=86400')
  deleteAccount(@Res() res: Response) {
    res.send(deleteAccountHtml());
  }
}
