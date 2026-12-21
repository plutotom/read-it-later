CREATE SEQUENCE "read-it-later_article_queue_seq" MAXVALUE 9007199254740991;
--> statement-breakpoint
-- A NULL position keeps existing articles in their original newest-first order.
ALTER TABLE "read-it-later_article" ADD COLUMN "queuePosition" bigint;
--> statement-breakpoint
-- All writers add new articles to the bottom, including native and API clients.
ALTER TABLE "read-it-later_article" ALTER COLUMN "queuePosition"
  SET DEFAULT nextval('public."read-it-later_article_queue_seq"');
