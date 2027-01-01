import { Module } from '@nestjs/common';
import { AppController } from './app.controller';
import { ConfigModule } from '@nestjs/config';
import { ServeStaticModule } from '@nestjs/serve-static';
import { join } from 'path';
import { DatabaseModule } from './database/database.module';
import { BusinessesModule } from './businesses/businesses.module';
import { ProductsModule } from './products/products.module';
import { DiscountsModule } from './discounts/discounts.module';
import { PricingModule } from './pricing/pricing.module';
import { DealsModule } from './deals/deals.module';
import { SearchModule } from './search/search.module';
import { PhotosModule } from './photos/photos.module';
import { WeatherModule } from './weather/weather.module';
import { ScrapingModule } from './scraping/scraping.module';
import { WebOffersModule } from './web-offers/web-offers.module';
import { InstagramModule } from './instagram/instagram.module';
import { ClassifyModule } from './classify/classify.module';
import { LearningModule } from './learning/learning.module';
import { ComposeModule } from './compose/compose.module';
import { TranscribeModule } from './transcribe/transcribe.module';
import { AccountsModule } from './accounts/accounts.module';
import { AuthModule } from './auth/auth.module';
import { CustomersModule } from './customers/customers.module';
import { VendorModule } from './vendor/vendor.module';
import { OwnerModule } from './owner/owner.module';
import { PublicModule } from './public/public.module';
import { RequestsModule } from './requests/requests.module';
import { ProfessionalsModule } from './professionals/professionals.module';
import { ModerationModule } from './moderation/moderation.module';
import { MailerModule } from './mailer/mailer.module';
import { LegalModule } from './legal/legal.module';
import { SpaModule } from './spa/spa.module';
import { VoteModule } from './vote/vote.module';

@Module({
  imports: [
    ConfigModule.forRoot({ isGlobal: true }),
    DatabaseModule,
    // تطبيق Flutter المبني للويب، على /app — المستخدم يفتحه من المتصفح
    // ويثبّته على الشاشة الرئيسية (manifest فيه display: standalone).
    // مبني بـ --base-href /app/ فكل أصوله تُطلب من تحت هذا المسار، ويستعمل
    // hash routing فلا يحتاج fallback: كل مسار داخلي بعد #.
    // نفس الأصل الذي يخدم الـ API، فلا CORS أصلاً.
    //
    // مُسجَّل قبل ServeStatic الخاص بلوحة التحكم عمداً: ذاك يردّ على كل GET
    // غير مطابق بـ index.html، فلو جاء أولاً لابتلع /app كلها.
    ServeStaticModule.forRoot({
      rootPath: join(__dirname, '..', 'webapp'),
      serveRoot: '/app',
      serveStaticOptions: {
        // لا كاش طويل لأي ملف هنا: Flutter لا يبصم أسماء ملفاته، فـ
        // main.dart.js يبقى بنفس الاسم في كل إصدار، وتخزينه سنة يعني أن من
        // زار مرة لا يصله أي تحديث. no-cache يسأل ولا يعيد التنزيل (304).
        setHeaders: (res) => {
          res.setHeader('Cache-Control', 'no-cache');
        },
      },
    }),
    // Static client assets (client/dist) — SPA page routes are handled
    // separately by SpaModule/SpaController since ServeStaticModule can't
    // fall back to index.html for unmatched routes on its own.
    ServeStaticModule.forRoot({
      rootPath: join(__dirname, '..', 'client', 'dist'),
      exclude: [
        '/search*',
        '/search/products*',
        '/deals*',
        '/classify*',
        '/compose*',
        '/transcribe*',
        '/places/*',
        '/submit-deal*',
        '/impressions*',
        '/search-gaps*',
        '/businesses*',
        '/products*',
        '/discounts*',
        '/requests*',
        '/professionals*',
        '/auth*',
        '/customer/*',
        '/vendor*',
        '/owner*',
        // الصفحتان القانونيتان يُصيّرهما LegalController لا ملف ثابت.
        '/privacy*',
        '/terms*',
        '/delete-account*',
        '/vote*',
        '/app*',
      ],
    }),
    BusinessesModule,
    ProductsModule,
    DiscountsModule,
    PricingModule,
    DealsModule,
    SearchModule,
    PhotosModule,
    WeatherModule,
    ScrapingModule,
    WebOffersModule,
    InstagramModule,
    ClassifyModule,
    LearningModule,
    ComposeModule,
    TranscribeModule,
    MailerModule,
    AccountsModule,
    AuthModule,
    CustomersModule,
    VendorModule,
    OwnerModule,
    PublicModule,
    RequestsModule,
    ProfessionalsModule,
    ModerationModule,
    LegalModule,
    VoteModule,
    SpaModule,
  ],
  controllers: [AppController],
})
export class AppModule {}
