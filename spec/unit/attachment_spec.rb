# frozen_string_literal: true

RSpec.describe Hanami::Mailer::Attachment do
  describe "inline filenames" do
    ["logo.png", "header-image.png", "email_banner@2x.png", "icons/logo.png", "my logo.png", "logo (1).png",
     "logo[1].png"].each do |filename|
      it "uses #{filename.inspect} as the content id" do
        attachment = described_class.new(filename: filename, content: "data", inline: true)

        expect(attachment.content_id).to eq(filename)
      end
    end

    ["a>b.png", "a<b.png", "logo.png\r\nX-Evil: 1", "logo.png\n", "lógo.png", "<logo.png>", "a\tb.png"].each do |filename|
      it "rejects #{filename.inspect}, which cannot form a valid content id" do
        expect { described_class.new(filename: filename, content: "data", inline: true) }
          .to raise_error(ArgumentError, /cannot be used as a Content-ID/)
      end
    end

    it "allows any filename for a non-inline attachment" do
      attachment = described_class.new(filename: "my lógo.png", content: "data")

      expect(attachment.filename).to eq("my lógo.png")
      expect(attachment.content_id).to be_nil
    end

    it "validates inline filenames given as runtime attachment hashes" do
      expect { described_class.from(filename: "a>b.png", content: "data", inline: true) }
        .to raise_error(ArgumentError, /cannot be used as a Content-ID/)
    end
  end
end
