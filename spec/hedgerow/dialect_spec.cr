require "../spec_helper"

private def sqlite_file : String?
  conn = Marten::DB::Connection.default
  return unless conn.is_a?(Marten::DB::Connection::SQLite)
  conn.open(&.scalar("SELECT file FROM pragma_database_list WHERE name = 'main'").as(String))
end

describe Hedgerow::DB::Dialect do
  describe ".retry_busy (ADR-0005 rule 7)" do
    it "retries a transaction that meets another connection's write lock, at most three times" do
      file = sqlite_file || next # PostgreSQL waits for row locks instead
      holder = DB.connect("sqlite3://#{file}?busy_timeout=0")
      contender = DB.connect("sqlite3://#{file}?busy_timeout=0")
      begin
        holder.exec("BEGIN IMMEDIATE") # the write lock, held by a real second connection
        attempts = 0
        spawn do
          sleep 75.milliseconds # released between the second and third attempt
          holder.exec("COMMIT")
        end
        Hedgerow::DB::Dialect.retry_busy do
          attempts += 1
          contender.exec("BEGIN IMMEDIATE")
          contender.exec("COMMIT")
        end
        attempts.should eq 3

        holder.exec("BEGIN IMMEDIATE")
        attempts = 0
        error = expect_raises(SQLite3::Exception) do
          Hedgerow::DB::Dialect.retry_busy do
            attempts += 1
            contender.exec("BEGIN IMMEDIATE")
          end
        end
        (error.code & 0xff).should eq 5 # SQLITE_BUSY
        attempts.should eq 3
        holder.exec("ROLLBACK")
      ensure
        holder.close
        contender.close
      end
    end

    it "does not retry other errors" do
      attempts = 0
      expect_raises(Exception, "boom") do
        Hedgerow::DB::Dialect.retry_busy do
          attempts += 1
          raise "boom"
        end
      end
      attempts.should eq 1
    end
  end
end
