-- العيادة ما تتعامل بالدولار: نوقف صندوق الدولار (يختفي من المصروفات والتحويلات)،
-- والسجلات القديمة إن وجدت تبقى كما هي.
update public.accounts set is_active = false where kind = 'cash_usd';
