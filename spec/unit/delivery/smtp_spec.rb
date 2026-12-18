# frozen_string_literal: true

require "mail"
require "net/smtp"
require "pp"

RSpec.describe Hanami::Mailer::Delivery::SMTP do
  subject(:smtp_delivery) { described_class.new(address: "smtp.example.com", port: 587) }

  let(:mailer_class) do
    Class.new(Hanami::Mailer) do
      from "noreply@example.com"
      to "user@example.com"
      subject "SMTP test"
    end
  end

  let(:mailer) { mailer_class.new(delivery_method: smtp_delivery) }

  before do
    # Prevent actual SMTP connections across all examples
    allow_any_instance_of(Mail::Message).to receive(:delivery_method)
    allow_any_instance_of(Mail::Message).to receive(:deliver!).and_return(nil)
  end

  describe "#inspect" do
    subject(:smtp_delivery) do
      described_class.new(address: "smtp.example.com", user_name: "user", password: "s3cret-pass")
    end

    it "filters the password" do
      expect(smtp_delivery.inspect).not_to include("s3cret-pass")
      expect(smtp_delivery.inspect).to include("[FILTERED]")
    end

    it "filters a password given with a string key" do
      delivery = described_class.new("password" => "s3cret-pass")

      expect(delivery.inspect).not_to include("s3cret-pass")
    end

    it "keeps the non-secret options visible" do
      expect(smtp_delivery.inspect).to include("smtp.example.com", "user")
    end

    it "filters the password from pretty_inspect" do
      expect(smtp_delivery.pretty_inspect).not_to include("s3cret-pass")
    end

    it "filters the password when the mailer is inspected" do
      expect(mailer.inspect).not_to include("s3cret-pass")
    end

    it "filters the password when the delivery result is inspected" do
      result = mailer.deliver

      expect(result.inspect).not_to include("s3cret-pass")
    end
  end

  describe "#call" do
    it "returns a successful Result when delivery succeeds" do
      result = mailer.deliver

      expect(result).to be_a(Hanami::Mailer::Delivery::Result)
      expect(result.success?).to be true
      expect(result.error).to be_nil
    end

    it "includes a Mail::Message as the response" do
      result = mailer.deliver

      expect(result.response).to be_a(Mail::Message)
    end

    it "includes the prepared message in the result" do
      result = mailer.deliver

      expect(result.message).to be_a(Hanami::Mailer::Message)
      expect(result.message.subject).to eq("SMTP test")
    end

    context "when Net::SMTPFatalError is raised" do
      let(:smtp_error) { Net::SMTPFatalError.new("550 Mailbox unavailable") }

      before do
        allow_any_instance_of(Mail::Message).to receive(:deliver!).and_raise(smtp_error)
      end

      it "returns a failed Result" do
        result = mailer.deliver

        expect(result.success?).to be false
        expect(result.error).to eq(smtp_error)
      end

      it "still includes the prepared message" do
        result = mailer.deliver

        expect(result.message).to be_a(Hanami::Mailer::Message)
        expect(result.message.subject).to eq("SMTP test")
      end
    end

    context "when Net::SMTPAuthenticationError is raised" do
      before do
        allow_any_instance_of(Mail::Message).to receive(:deliver!)
          .and_raise(Net::SMTPAuthenticationError.new("Authentication failed"))
      end

      it "returns a failed Result with the authentication error" do
        result = mailer.deliver

        expect(result.success?).to be false
        expect(result.error.message).to include("Authentication failed")
      end
    end

    context "when the message has both bodies and an attachment" do
      let(:message) do
        Hanami::Mailer::Message.new(
          from: "noreply@example.com",
          to: "user@example.com",
          subject: "SMTP test",
          html_body: "<h1>Hi</h1>",
          text_body: "Hi",
          attachments: [
            Hanami::Mailer::Attachment.new(
              filename: "invoice.pdf",
              content: "%PDF-1.4 fake",
              content_type: "application/pdf"
            )
          ]
        )
      end

      let(:mail) { smtp_delivery.call(message).response }

      it "nests the bodies in a multipart/alternative under multipart/mixed" do
        expect(mail.mime_type).to eq("multipart/mixed")

        alternative = mail.parts.find { |part| part.mime_type == "multipart/alternative" }
        expect(alternative).not_to be_nil
        expect(alternative.parts.map(&:mime_type)).to contain_exactly("text/plain", "text/html")
      end

      it "orders the bodies before the attachment under multipart/mixed" do
        expect(mail.parts.map(&:mime_type)).to eq(["multipart/alternative", "application/pdf"])
        expect(mail.attachments.map(&:filename)).to eq(["invoice.pdf"])
      end
    end

    context "when the message has both bodies and no attachments" do
      let(:message) do
        Hanami::Mailer::Message.new(
          from: "noreply@example.com",
          to: "user@example.com",
          subject: "SMTP test",
          html_body: "<h1>Hi</h1>",
          text_body: "Hi"
        )
      end

      let(:mail) { smtp_delivery.call(message).response }

      it "produces a multipart/alternative with the text and HTML parts" do
        expect(mail.mime_type).to eq("multipart/alternative")
        expect(mail.parts.map(&:mime_type)).to contain_exactly("text/plain", "text/html")
        expect(mail.text_part.decoded).to eq("Hi")
        expect(mail.html_part.decoded).to eq("<h1>Hi</h1>")
      end
    end

    context "when the message has only an HTML body" do
      let(:message) do
        Hanami::Mailer::Message.new(
          from: "noreply@example.com",
          to: "user@example.com",
          subject: "SMTP test",
          html_body: "<h1>Hi</h1>"
        )
      end

      let(:mail) { smtp_delivery.call(message).response }

      it "produces a single text/html body" do
        expect(mail.mime_type).to eq("text/html")
        expect(mail.body.decoded).to eq("<h1>Hi</h1>")
      end
    end

    context "when the message has only a text body" do
      let(:message) do
        Hanami::Mailer::Message.new(
          from: "noreply@example.com",
          to: "user@example.com",
          subject: "SMTP test",
          text_body: "Hi"
        )
      end

      let(:mail) { smtp_delivery.call(message).response }

      it "produces a single text/plain body" do
        expect(mail.mime_type).to eq("text/plain")
        expect(mail.body.decoded).to eq("Hi")
      end
    end

    context "when the message has the full set of address fields and headers" do
      let(:message) do
        Hanami::Mailer::Message.new(
          from: "noreply@example.com",
          to: "user@example.com",
          cc: "cc@example.com",
          bcc: "bcc@example.com",
          reply_to: "reply@example.com",
          return_path: "bounce@example.com",
          subject: "SMTP test",
          text_body: "Hi",
          headers: {"X-Custom" => "yes"}
        )
      end

      let(:mail) { smtp_delivery.call(message).response }

      it "sets every address field on the mail" do
        expect(mail.cc).to eq(["cc@example.com"])
        expect(mail.bcc).to eq(["bcc@example.com"])
        expect(mail.reply_to).to eq(["reply@example.com"])
        expect(mail.return_path).to eq("bounce@example.com")
      end

      it "sets custom headers on the mail" do
        expect(mail["X-Custom"].value).to eq("yes")
      end
    end

    context "when the message has no to recipient" do
      let(:message) do
        Hanami::Mailer::Message.new(
          from: "noreply@example.com",
          bcc: "bcc@example.com",
          subject: "SMTP test",
          text_body: "Hi"
        )
      end

      let(:mail) { smtp_delivery.call(message).response }

      it "omits the To header and keeps the bcc recipient" do
        expect(mail.to).to be_nil
        expect(mail.bcc).to eq(["bcc@example.com"])
      end
    end

    context "when the message has a single body and an attachment" do
      let(:message) do
        Hanami::Mailer::Message.new(
          from: "noreply@example.com",
          to: "user@example.com",
          subject: "SMTP test",
          text_body: "Hi",
          attachments: [
            Hanami::Mailer::Attachment.new(
              filename: "invoice.pdf",
              content: "%PDF-1.4 fake",
              content_type: "application/pdf"
            )
          ]
        )
      end

      let(:mail) { smtp_delivery.call(message).response }

      it "attaches the file as a non-inline sibling of the body" do
        expect(mail.mime_type).to eq("multipart/mixed")

        attachment = mail.attachments.first
        expect(attachment.inline?).to be false
        expect(attachment.filename).to eq("invoice.pdf")
      end

      it "preserves the text body alongside the attachment" do
        text = mail.parts.find { |part| part.mime_type == "text/plain" }

        expect(text).not_to be_nil
        expect(text.decoded).to eq("Hi")
      end
    end

    context "when the message has an inline attachment" do
      let(:message) do
        Hanami::Mailer::Message.new(
          from: "noreply@example.com",
          to: "user@example.com",
          subject: "SMTP test",
          text_body: "Hi",
          attachments: [
            Hanami::Mailer::Attachment.new(
              filename: "logo.png",
              content: "fake-png",
              content_type: "image/png",
              inline: true
            )
          ]
        )
      end

      let(:mail) { smtp_delivery.call(message).response }

      it "marks the attachment as inline with a content id" do
        attachment = mail.attachments.first

        expect(attachment.inline?).to be true
        expect(attachment.filename).to eq("logo.png")
        expect(attachment.content_id).not_to be_nil
      end
    end

    context "when the message has both bodies, an inline attachment and a regular attachment" do
      let(:message) do
        Hanami::Mailer::Message.new(
          from: "noreply@example.com",
          to: "user@example.com",
          subject: "SMTP test",
          html_body: "<img src=\"cid:logo.png\">",
          text_body: "Hi",
          attachments: [
            Hanami::Mailer::Attachment.new(filename: "logo.png", content: "fake-png", inline: true),
            Hanami::Mailer::Attachment.new(filename: "invoice.pdf", content: "%PDF-1.4 fake")
          ]
        )
      end

      let(:mail) { smtp_delivery.call(message).response }

      it "lists each attachment exactly once" do
        expect(mail.attachments.map(&:filename)).to contain_exactly("logo.png", "invoice.pdf")
        expect(mail.attachments.find(&:inline?).filename).to eq("logo.png")
      end

      it "survives an encode and re-parse round trip" do
        reparsed = Mail.new(mail.encoded)

        expect(reparsed.attachments.map(&:filename)).to contain_exactly("logo.png", "invoice.pdf")
        expect(reparsed.text_part.decoded).to eq("Hi")
        expect(reparsed.html_part.decoded).to eq("<img src=\"cid:logo.png\">")
      end
    end

    describe "encoding" do
      let(:mail) { smtp_delivery.call(message).response }

      context "with non-ASCII bodies and attachments" do
        let(:message) do
          Hanami::Mailer::Message.new(
            from: "noreply@example.com",
            to: "user@example.com",
            subject: "Café ☕",
            html_body: "<p>Café ☕</p>",
            text_body: "Café ☕",
            attachments: [Hanami::Mailer::Attachment.new(filename: "invoice.pdf", content: "%PDF-1.4 fake")]
          )
        end

        it "declares the message charset on every body part" do
          alternative = mail.parts.find { |part| part.mime_type == "multipart/alternative" }

          expect(alternative.parts.map(&:charset)).to all(eq("UTF-8"))
        end

        it "round trips the bodies and subject through encoding" do
          reparsed = Mail.new(mail.encoded)

          expect(reparsed.subject).to eq("Café ☕")
          expect(reparsed.text_part.decoded).to eq("Café ☕")
          expect(reparsed.html_part.decoded).to eq("<p>Café ☕</p>")
        end
      end

      context "with a single non-ASCII body" do
        let(:message) do
          Hanami::Mailer::Message.new(
            from: "noreply@example.com",
            to: "user@example.com",
            subject: "SMTP test",
            text_body: "Café ☕"
          )
        end

        it "declares the message charset on the body" do
          expect(mail.charset).to eq("UTF-8")
          expect(Mail.new(mail.encoded).body.decoded.force_encoding("UTF-8")).to eq("Café ☕")
        end
      end

      context "with a multi-line body" do
        let(:message) do
          Hanami::Mailer::Message.new(
            from: "noreply@example.com",
            to: "user@example.com",
            subject: "SMTP test",
            text_body: "line one\nline two\n"
          )
        end

        it "emits CRLF line endings on the wire" do
          expect(mail.encoded).not_to match(/(?<!\r)\n/)
        end

        it "includes a MIME-Version header" do
          expect(mail.encoded).to match(/^MIME-Version: 1\.0\r$/)
        end
      end
    end
  end
end

RSpec.describe Hanami::Mailer::Delivery::SMTP, "connection settings" do
  let(:message) do
    Hanami::Mailer::Message.new(
      from: "noreply@example.com",
      to: "user@example.com",
      subject: "SMTP test",
      text_body: "Hi"
    )
  end

  # Captures the Net::SMTP session Mail builds, stubbing #start so no connection is opened.
  let(:sessions) { [] }

  before do
    allow(Net::SMTP).to receive(:new).and_wrap_original do |original, *args|
      original.call(*args).tap do |smtp|
        allow(smtp).to receive(:start)
        sessions << smtp
      end
    end
  end

  def deliver_with(**options)
    described_class.new(address: "smtp.example.com", port: 587, **options).call(message)
  end

  def session
    sessions.last
  end

  it "connects to the configured address and port" do
    deliver_with

    expect(Net::SMTP).to have_received(:new).with("smtp.example.com", 587)
  end

  it "passes authentication options to the session" do
    deliver_with(domain: "example.com", user_name: "user", password: "secret", authentication: :plain)

    expect(session).to have_received(:start).with("example.com", "user", "secret", :plain)
  end

  it "defaults to opportunistic STARTTLS" do
    deliver_with

    expect(session.starttls?).to eq(:auto)
    expect(session.tls?).to be false
  end

  it "requires STARTTLS when enable_starttls is true" do
    deliver_with(enable_starttls: true)

    expect(session.starttls?).to eq(:always)
  end

  it "accepts the :always and :auto values for enable_starttls" do
    deliver_with(enable_starttls: :always)
    expect(session.starttls?).to eq(:always)

    deliver_with(enable_starttls: :auto)
    expect(session.starttls?).to eq(:auto)
  end

  it "disables STARTTLS when enable_starttls_auto is false" do
    deliver_with(enable_starttls_auto: false)

    expect(session.starttls?).to be false
  end

  it "uses implicit TLS when tls is true" do
    deliver_with(port: 465, tls: true)

    expect(session.tls?).to be true
    expect(session.starttls?).to be false
  end

  it "raises rather than returning a failed result when tls and STARTTLS are both enabled" do
    expect { deliver_with(port: 465, tls: true, enable_starttls_auto: true) }
      .to raise_error(ArgumentError, /mutually exclusive/)
  end
end
