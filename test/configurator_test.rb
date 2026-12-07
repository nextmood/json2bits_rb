

require "test_helper"
#require "#{Rails.root}/app/grammars/binary_serializer.rb"

class ConfiguratorTest < Minitest::Test
  # called before every single test
  def setup 
    @parser = ::ConfiguratorParser.new
  end

  def test_parsing_a_non_compliant_input
    assert_nil @parser.parse("whatever truc n")
  end

  def test_it_should_parse_data_fragment_definitions
    assert parsed = @parser.parse("STATIC(endian=big)\ndevice_index INTEGER(4)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\ndevice_index INTEGER(4) // either 4, 8, 12 or 16 bits depending on the configuration\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\nmac_address HEXA(6)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\nchild_added SEQUENCE(device_index;mac_address)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\nchild_added SEQUENCE(device_index;mac_address)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\ndevice_death VOID\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\nalarm SYMBOL(4;too_many_reboot;too_many_resync;battery_low;battery_critical;too_many_accelerometer_wake_up;accelerometer_has_detected_motion;accelerometer_has_detected_freefall)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\ntemperature FLOAT(4;5.0;200.0)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\nalarm_type SYMBOL(4;too_many_reboot;too_many_resync;battery_low;battery_critical;too_many_accelerometer_wake_up;accelerometer_has_detected_motion;accelerometer_has_detected_freefall)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\ntemperature_value FLOAT(4;5.0;200.0)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\nbattery_level_value FLOAT(4;0.0;100.0) \n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\ndevice_index INTEGER(4)\ndevice_index_origin ALIAS(device_index)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\nchild_added SEQUENCE(device_index_origin;device_index;mac_address)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\ndevice_index INTEGER(4)\ndevice_death ALIAS(device_index)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\ndevice_index_origin INTEGER(4)\nalarm_type SYMBOL(4;too_many_reboot;too_many_resync)\nalarm SEQUENCE(device_index_origin;alarm_type)\n")
    assert parsed.value
    assert parsed = @parser.parse("STATIC(endian=big)\ntemperature FLOAT(4;5.0;200.0)\ndevice_index INTEGER(4)\nmeasurement XOR(2;[0x01:device_index;0x02:temperature])\n")
    assert parsed.value
  end

  def test_it_should_parse_a_composite_sequence
    assert parsed = @parser.parse(
      "STATIC(endian=big)\nspeed INTEGER(7)
       altitude INTEGER(15)
       position SEQUENCE(speed;altitude)\n")
    codecs = parsed.value
    codec_sequence = codecs.key_2_codec("position")
    assert codec_sequence.is_a?(CodecSequence)
    
    assert_equal [0b00011010, 0b00000000, 0b01001000], codec_sequence.serialize_to_bytes({"speed" => 13, "altitude" => 18})

  end

  def test_it_should_parse_a_composite_xor
    assert parsed = @parser.parse(
      "STATIC(endian=big)\ndevice_index_short INTEGER(7)
       device_index_long INTEGER(15)
       device_index XOR(1;[0x00:device_index_short;0x01:device_index_long])\n")

    codecs = parsed.value
    codec_xor = codecs.key_2_codec("device_index")
    assert codec_xor.is_a?(CodecXor)

    assert_equal [0b00001101], codec_xor.serialize_to_bytes({"device_index_short" => 13})

    assert_equal [0b10000000, 0b11111111], codec_xor.serialize_to_bytes({"device_index_long" => 255})

  end

  def test_it_should_parse_a_list
    assert parsed = @parser.parse(
      "STATIC(endian=big)\ndevice_index INTEGER(4)
       temperature FLOAT(4;0.0;100.0)
       measurement XOR(2;[0x01:device_index;0x02:temperature])
       measurements LIST(measurement)\n")

    codecs = parsed.value
    codec_list = codecs.key_2_codec("measurements")
    assert codec_list.is_a?(CodecList)

    payload = [
      { "device_index" => 5 },
      { "temperature" => 100.0 },
      { "device_index" => 10 }
    ]

    bytes = codec_list.serialize_to_bytes(payload)

    decoded = codec_list.deserialize_from_bytes(bytes)
    assert_equal payload, decoded
  end

  def test_it_should_parse_and_compile_the_configuration_file
    configuration = File.read("test/configuration.txt")
    assert parsed = @parser.parse(configuration)
    codecs = parsed.value
    assert codecs.is_a?(Codecs)
    assert_equal 21, codecs.dictionnary.size
    assert_equal ["nid", "timestamp", "acknowledgement", "too_many_reboot_alarm", "too_many_resync_alarm", "battery_indicator_alarm", "too_many_accelerometer_wake_up_alarm", "accelerometer_alarm", "add_child_nid", "lost_child_nid", "new_parent_nid", "temperature", "repeat_nb_time", "repeat_delay", "repeat_cmd", "set_temperature", "signal_ack_required", "signal_up_reserved", "signal_up_flags", "signal", "signals"], codecs.dictionnary.keys

    codec_signal = codecs.key_2_codec("signal")
    assert codec_signal.is_a?(CodecXor)

    codec_signals = codecs.key_2_codec("signals")
    assert codec_signals.is_a?(CodecList)

    # testing statics
    codec_too_many_reboot_alarm = codecs.key_2_codec("too_many_reboot_alarm")
    assert codec_too_many_reboot_alarm.statics["ack_required"]

    # serialize and deserialize a simple list of signals
    ts = Time.utc(2026, 2, 10, 13, 42, 4, 743_000)
    input_ori = [{"nid" => 45, "signal_up_flags" => {"signal_ack_required" => false, "signal_up_reserved" => 0}, "timestamp" => ts, "add_child_nid" => 12}]
    writer = BitStream.new
    codec_signals.serialize(writer, input_ori)

    assert_equal  (8 + 16 + 8 + 48) + (16), writer.nb_bits_written
    assert_equal [0x01, 0x00, 0x2d, 0x00, 0xc7, 0xfe, 0xf9, 0xdc, 0xbf, 0x00, 0x00, 0x0c], writer.bytes

    reader = BitStream.new(bytes: writer.bytes.dup)
    input_bis = codec_signals.deserialize(reader)
    assert_equal input_ori, input_bis
  end

  def test_xor_prefix_except_excludes_all_prefixes
    # 0x66 (acknowledgement): nid[except:0x66] and timestamp[except:0x66] both excluded
    configuration = File.read("test/configuration.txt")
    codecs = @parser.parse(configuration).value
    codec_signal = codecs.key_2_codec("signal")

    input = {"signal_up_flags" => {"signal_ack_required" => false, "signal_up_reserved" => 0}, "acknowledgement" => nil}
    writer = BitStream.new
    codec_signal.serialize(writer, input)

    assert_equal 16, writer.nb_bits_written
    assert_equal [0x66, 0x00], writer.bytes

    reader = BitStream.new(bytes: writer.bytes.dup)
    assert_equal input, codec_signal.deserialize(reader)
  end

  def test_xor_prefix_except_excludes_one_prefix
    # 0x34 (accelerometer_alarm): nid present, timestamp[except:0x34] excluded
    configuration = File.read("test/configuration.txt")
    codecs = @parser.parse(configuration).value
    codec_signal = codecs.key_2_codec("signal")

    input = {"nid" => 99, "signal_up_flags" => {"signal_ack_required" => false, "signal_up_reserved" => 0}, "accelerometer_alarm" => "motion"}
    writer = BitStream.new
    codec_signal.serialize(writer, input)

    assert_equal 8 + 16 + 8 + 8, writer.nb_bits_written

    reader = BitStream.new(bytes: writer.bytes.dup)
    assert_equal input, codec_signal.deserialize(reader)
  end

  def test_blank_and_comment_lines_between_definitions_and_inside_lists
    configuration = <<~TXT
      // A protocol, commented

      STATIC(endian=little) // globals

      // Addressing
      nid INTEGER(16)

        // indented comment
      code INTEGER(8) // trailing comment

      temperature INTEGER(8)
      alarm VOID
      signal XOR(8;[
              // measures
              0x01:temperature;

              // alarms
              0x02:alarm // the last one
              ];
          nid)
      // the end
    TXT
    assert parsed = @parser.parse(configuration)
    codecs = parsed.value
    assert_equal %w[nid code temperature alarm signal], codecs.dictionnary.values.map(&:key)
    assert_equal "little", codecs.globals("endian")

    signal = codecs.key_2_codec("signal")
    input = {"temperature" => 20, "nid" => 7}
    writer = BitStream.new
    signal.serialize(writer, input)
    assert_equal input, signal.deserialize(BitStream.new(bytes: writer.bytes.dup))
  end

  def test_a_comment_line_is_not_a_definition
    assert_nil @parser.parse("STATIC(endian=big)\n// nid INTEGER(16)\n")
    assert @parser.parse("STATIC(endian=big)\n// nid INTEGER(16)\ncode INTEGER(8)\n")
  end

  def test_it_should_parse_statics
    assert parsed = @parser.parse("STATIC(endian=big)\ntemperature FLOAT(4;0.0;100.0) STATIC(unit=celsius;precision=2;readonly)\n")
    codecs = parsed.value
    codec = codecs.key_2_codec("temperature")

    assert_equal({ "unit" => "celsius", "precision" => 2, "readonly" => true }, codec.statics)
  end

  def test_it_should_parse_static_boolean_values
    assert parsed = @parser.parse("STATIC(endian=big)\ncmd VOID STATIC(ack_required=true;readonly=false)\n")
    codec = parsed.value.key_2_codec("cmd")

    assert_equal({ "ack_required" => true, "readonly" => false }, codec.statics)
  end

  def test_it_should_parse_static_string_value
    assert parsed = @parser.parse("STATIC(endian=big)\ntemperature FLOAT(4;0.0;100.0) STATIC(unit=\"degrees celsius\";label=\"temp sensor\")\n")
    codec = parsed.value.key_2_codec("temperature")

    assert_equal({ "unit" => "degrees celsius", "label" => "temp sensor" }, codec.statics)
  end

  def test_it_should_parse_readme_example
    config = <<~CFG
          STATIC(endian=big)
          longitude FLOAT(7;2.0;5.0)
          latitude FLOAT(7;40.0;42.0)
          position SEQUENCE(longitude;latitude)
          battery_percent FLOAT(8;0.0;100.0)
          battery_status SYMBOL(3;ok;charging;low)
          device_index INTEGER(4)
          measurement XOR(3;[0x01:position;0x02:battery_percent;0x03:battery_status;0x04:device_index])
          measurements LIST(measurement)
      CFG

    parser = ConfiguratorParser.new
    ast = parser.parse(config) or raise Json2Bits::ConfigurationError, parser.failure_reason
    assert ast
    codecs = ast.value

    # Keys coming from the parser are strings
    measurements = codecs.key_2_codec("measurements")
    assert measurements.is_a?(CodecList)

    payload = [
      { "battery_percent" => 80.0 },
      { "position" => { "longitude" => 5.0, "latitude" => 40.0 } },
      { "device_index" => 13 },
      { "battery_status" => "charging" },
      { "device_index" => 5 }
    ]

    bytes = measurements.serialize_to_bytes(payload)
    assert_equal [0b01011001, 0b10000111, 0b11111000, 0b00001001, 0b10101100, 0b11000101], bytes

    decoded = measurements.deserialize_from_bytes(bytes)
    assert_equal payload, decoded

  end

end
