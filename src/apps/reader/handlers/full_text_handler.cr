module Reader
  # `/entries/<entry id>/full-text` (ADR-0012). GET is the reader's lazy frame: it extracts a pending
  # entry inside the request, under the claim the worker uses too (ADR-0007), and answers the frame;
  # without a frame (no JavaScript, the reload link) it goes back to `next`. POST is "Load full
  # text": it makes the entry pending, extracts it the same way and redirects back; for a reader
  # whose subscription says `never`, to `next` with `full_text=1`, which shows the stored text
  # (fetched only when there is none). Both share one
  # 10 s deadline for robots.txt and the page (ADR-0009), and both extract only while this process
  # has a reader slot free for the host (`Pipeline.run_for_reader`). A prefetch or a precache
  # extracts nothing (Stage 3). The entry is the signed-in user's or 404.
  class FullTextHandler < Marten::Handler
    include Accounts::SignedIn
    include Hedgerow::RedirectBack
    http_method_names :get, :post

    DEADLINE = 10.seconds

    def get
      row = own_row
      entry = row.entry!
      extract(entry) if entry.extraction_status == "pending" && !ListPage.prefetch?(request)
      path = request.query_params["next"]?.to_s
      here = Hedgerow.local_path?(path) ? path : default_path(row)
      return redirect(here) unless request.turbo_frame?

      response = render("reader/_reader.html", context: {
        entry: {id: entry.id!, frame_only: true, lang: row.feed!.language.try { |lang| lang if lang.matches?(ListPage::LANGUAGE) },
                full_text: FullText.build(entry, here, lazy: false)},
      })
      response.headers["Cache-Control"] = "no-store" # the state changes; the same URL also redirects
      response
    end

    def post
      row = own_row
      entry = row.entry!
      pended = entry.url.try(&.matches?(Extraction::Pipeline::HTTP)) &&
               Feeds::Entry.filter(pk: entry.pk, extraction_status__in: %w(none failed))
                 .update(extraction_status: "pending", extraction_attempts: 0, extraction_locked_until: Feeds::Feed::EPOCH) == 1
      extract(entry) if pended || entry.extraction_status == "pending" # stored text: nothing to fetch
      back = back_or(default_path(row))
      return redirect(back) unless user.subscriptions.filter(feed_id: row.feed_id, full_text: "never").exists?

      uri = URI.parse(back)
      uri.query_params = uri.query_params.tap { |query| query["full_text"] = "1" }
      redirect(uri.to_s)
    end

    private def own_row : Feeds::UserEntry
      user.user_entries.join(:entry, :feed).get(entry_id: params["id"]) || raise Marten::HTTP::Errors::NotFound.new("Not found")
    end

    private def extract(entry : Feeds::Entry) : Nil
      Extraction::Pipeline.run_for_reader(entry, Time.instant + DEADLINE)
      entry.reload
    end

    private def default_path(row : Feeds::UserEntry) : String
      reverse("scopes:entry", scope: "all", entry_id: row.entry_id!.as(Int))
    end
  end
end
