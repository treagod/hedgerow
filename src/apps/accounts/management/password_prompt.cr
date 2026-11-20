require "io/console"

module Accounts
  # The new password for a management command: one line from stdin with `--password-stdin`,
  # otherwise asked twice, without echo on a terminal (ADR-0004).
  module PasswordPrompt
    private def read_new_password(from_stdin : Bool) : String
      password = if from_stdin
                   read_line
                 else
                   first = ask(I18n.t("accounts.management.password_prompt"))
                   unless ask(I18n.t("accounts.management.password_confirmation")) == first
                     print_error_and_exit(I18n.t("accounts.management.password_mismatch"))
                   end
                   first
                 end
      if problem = Password.problem(password)
        print_error_and_exit(I18n.t(problem, min: Password::MIN_CHARS, max: Password::MAX_BYTES))
      end
      password
    end

    private def ask(label : String) : String
      print(label, ending: "")
      read_line
    end

    private def read_line : String
      io = stdin
      if io.is_a?(IO::FileDescriptor) && io.tty?
        line = io.noecho(&.gets)
        print("")
      else
        line = io.gets
      end
      line.to_s.chomp
    end
  end
end
