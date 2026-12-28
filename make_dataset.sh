#!/bin/sh
#SBATCH --account=ACF-UTK0011
#SBATCH --partition=short
#SBATCH --qos=short
#SBATCH --nodes=1
#SBATCH --ntasks=48
#SBATCH --time=03:00:00
#SBATCH --output=/dev/null
#SBATCH --error=/dev/null

if test $# -lt 9
then
  echo \
    usage: \
    sh make_dataset.sh \
    fred_dir \
    new_dataset_name \
    new_dataset_parent_dir \
    num_images_per_sequence \
    ignore_first_frames \
    crop \
    seed \
    threads \
    debug 1>&2
  exit 1
fi

# This should be the location of my FRED repo

if test ! -d "$1"
then
  echo error: bad FRED directory: "$1" 1>&2
  exit 2
else
  fred="$1"
fi

# This should be the name of the dataset you
# are making

if test "$2" = ""
then
  echo error: empty string given for new dataset name 1>&2
  exit 3
else
  name="$2"
fi

# This should be the name of the directory where
# you want to put the dataset you are making

if test ! -d "$3"
then
  echo error: bad new dataset parent directory: "$3" 1>&2
  exit 4
else
  parent="$3"
  dir="$parent"/"$name"
  if test -d "$dir"
  then
    echo error: dataset already exists 1>&2
    exit 5
  else
    mkdir \
      "$dir" \
      "$dir"/train \
      "$dir"/test \
      "$dir"/event \
      "$dir"/event/images \
      "$dir"/event/images/train \
      "$dir"/event/images/test \
      "$dir"/event/labels \
      "$dir"/event/labels/train \
      "$dir"/event/labels/test
  fi
fi

# This is the number of images from each video
# that you want to include in your dataset. If
# you want to include every image, then you can
# specify a number like 10,000, which is higher
# than the greatest number of frames for any
# particular video

if test "$4" -lt 0
then
  echo error: bad number of images per sequence: $4 1>&2
  exit 6
else
  s=$4
fi

# The first frames of many of the videos seem to have
# a phone in the way. This argument is for determining
# whether or not you'd like to ignore the first 300
# frames, which should ensure that none of those frames
# get put into the dataset you're creating

case "$5" in
true) ignore=true ;;
false) ignore=false ;;
*) echo \
     error: \
     ignore_first_frames should be \"true\" or \"false\" 1>&2
   exit 7 ;;
esac


# Cropping is for TinyissimoYOLO. We crop in the
# center. The cropped images have resolution 288 x 512.
# Annotations whose center coordinates lie outside of
# this region are discarded

case "$6" in
true) crop=true ;;
false) crop=false ;;
*) echo error: crop should be \"true\" or \"false\" 1>&2
   exit 8 ;;
esac

# We use ImageMagick to do the cropping. On a
# cluster running Slurm that has ImageMagick like the
# one here at UT, we just need to do a "module load."
# If you're on a machine that's not running Slurm,
# then you'll need to comment out these four lines,
# and just make sure that you can run the "magick"
# command, as is done below

if test $crop = true
then
  module load imagemagick
fi

# Here we just try to make sure the seed
# is a nonnegative integer

if ! echo "$7" | awk '{
                   if ($0 !~ /^[0-9][0-9]*$/) {
                     exit 1
                   }
                 }'
then
  echo error: bad seed: "$7" 1>&2
  exit 9
else
  seed=$7
fi

# The more threads the better. The script takes
# close to an hour and a half when using every
# image in the dataset and working with 48 threads

if test "$8" -lt 1
then
  echo error: bad number of threads: $8 1>&2
  exit 10
else
  np=0
  threads=$8
fi

# This just lets you step through the commands
# being invoked by the script

case "$9" in
true) debug=true ;;
false) debug=false ;;
*) echo error: debug should be \"true\" or \"false\" 1>&2
   exit 11 ;;
esac

if test $debug = true
then
  set -x
fi

# This is where the files live

part=https://huggingface.co/datasets
part=$part/GabrieleMagrini/FRED/resolve/main

cd "$fred"

for i in train test
do

  # For each sequence (video)

  while read j
  do

    # Sleep to try to avoid issues when downloading
    # a bunch of files

    ( sleep $np

    # Download a sequence and unzip it

    ( cd "$dir"/$i

    url=$part/$i/$j.zip

    while :
    do

      # This is where we do the download

      wget -q $url &

      pid=$!

      sleep 300

      # If the download is still going, give
      # it five more minutes

      if kill -0 $pid 2> /dev/null
      then

        sleep 300

        # If the download is still going,
        # kill it, and try it again

        if kill -0 $pid 2> /dev/null
        then

          kill $pid 2> /dev/null
          wait $pid 2> /dev/null

        # Otherwise the download completed

        else

          wait $pid 2> /dev/null

          status=$?

          # If the download was successful, then
          # we're done

          if test $status -eq 0
          then
            break
          fi
        fi

      # Otherwise the download completed

      else

        wait $pid 2> /dev/null

        status=$?

        # If the download was successful, then
        # we're done

        if test $status -eq 0
        then
          break
        fi
      fi

      # If we're here, then we're going to retry
      # the download

      rm -rf $j.zip

    done

    # Unzip it

    unzip $j.zip > /dev/null
    rm $j.zip )

    # This is where these image and label
    # files will live

    mkdir \
      "$dir"/event/images/$i/$j \
      "$dir"/event/labels/$i/$j

    # Some image filenames need fixed

    ( cd "$dir"/$i/$j/Event/Frames
    for k in *
    do
      if ! echo $k | grep -q frame
      then
        mv $k `echo $k | sed 's/_/_frame_/2'`
      fi
    done )

    # List the frames in order of frame number

    ls "$dir"/$i/$j/Event/Frames |
    sed 's/_/_ /3
         s/.png/ .png/' |
    sort -n -k 2 | sed 's/ //g' | cat -n |

    # Optionally exclude the first 300 frames
    # from consideration

    if test $ignore = true
    then
      tail -n +301
    else
      tee /dev/null
    fi |    

    # Prepend a random number to each line

    awk \
      -v seed=$seed \
    'BEGIN {
      srand(seed)
      while (getline) {
        printf("%f %d %s\n", rand(), $1, $2)
      }
    }' |

    # Sort to randomize, then take the first $s

    sort -n | head -n $s |

    # For each frame, move it (possibly after
    # cropping it), and create its label file

    while read junk pos df
    do

      # Crop or just move

      if test $crop = true
      then

        # This says the cropped image starts at pixel
        # (384, 216) and has resolution 288 x 512

        magick \
          "$dir"/$i/$j/Event/Frames/$df \
          -crop 512x288+384+216 \
          +repage \
          "$dir"/event/images/$i/$j/$df

      else
        mv \
          "$dir"/$i/$j/Event/Frames/$df \
          "$dir"/event/images/$i/$j
      fi

      # Create the label file using coordinates.txt

      t=`expr $pos \* 33333`

      sed 's/\(\....\):/\1000/
           s/\(\.....\):/\100/
           s/\(\......\):/\10/
           s/\.//
           s/://
           s/,//g' "$dir"/$i/$j/coordinates.txt |

      # The grep here grabs the relevant annotations

      grep "^$t " | uniq |

      # The awk program creates a YOLO style label
      # file with labels of the form
      # 
      #   class x y width height
      # 
      # where (x, y) denotes the center coordinate
      # of the bounding box

      awk \
        -v lf=$df \
        -v labels="$dir"/event/labels/$i/$j \
        -v debug=$debug \
      'BEGIN {
        sub(/png/, "txt", lf)
        if (debug == "true") {
          cmd = "set -x\n"
        } else {
          cmd = ""
        }
        cmd = cmd "echo '\''a\n"
        while (getline) {
          # label = $7
          # for (i = 8; i <= NF; i++) {
          #   label = label " " $i
          # }
          # if (label ~ /Betafpv air75/) {
          #   cmd = cmd 0
          # } else if (label ~ /DarwinFPV cineape20/) {
          #   cmd = cmd 1
          # } else if (label ~ /DJI Mini 2/) {
          #   cmd = cmd 2
          # } else if (label ~ /DJI Mini 3/) {
          #   cmd = cmd 3
          # } else if (label ~ /DJI Tello EDU/) {
          #   cmd = cmd 4
          # }
          cmd = cmd 0
          if ($2 < 0) $2 = 0
          if ($3 < 0) $3 = 0
          if ($4 > 1280) $4 = 1280
          if ($5 > 720) $5 = 720
          cmd = cmd " " ($2 + ($4 - $2) / 2) / 1280
          cmd = cmd " " ($3 + ($5 - $3) / 2) / 720
          cmd = cmd " " ($4 - $2) / 1280
          cmd = cmd " " ($5 - $3) / 720
          cmd = cmd "\n"
        }
        cmd = cmd ".\n"
        cmd = cmd "w " labels "/" lf "'\'' | ed -s"
        if (debug == "true") {
          cmd = cmd "\n"
          cmd = cmd "set +x"
        }
        system(cmd)
      }'

      # If we're cropping, then we keep only those
      # bounding boxes whose center coordinates are
      # within the cropped frame

      lf=`echo $df | sed 's/png/txt/'`

      if test $crop = true
      then
        awk '{
          if (NR == 1) printf(",c\n")
          x = $2 * 1280
          y = $3 * 720
          w = $4 * 1280
          h = $5 * 720
          if (x < 384 || x >= 896 || y < 216 || y >= 504) next
          xmin = x - w / 2 - 384
          ymin = y - h / 2 - 216
          xmax = x + w / 2 - 384
          ymax = y + h / 2 - 216
          if (xmin < 0) xmin = 0
          if (ymin < 0) ymin = 0
          if (xmax > 512) xmax = 512
          if (ymax > 288) ymax = 288
          x = (xmin + (xmax - xmin) / 2) / 512
          y = (ymin + (ymax - ymin) / 2) / 288
          w = (xmax - xmin) / 512
          h = (ymax - ymin) / 288
          printf("%s %f %f %f %f\n", $1, x, y, w, h)
        }

        END {
          if (NR > 0) {
            printf(".\n")
            printf("w\n")
          }
        }' "$dir"/event/labels/$i/$j/$lf |
        ed -s "$dir"/event/labels/$i/$j/$lf
      fi

    done

    # We're done with the downloaded directory,
    # so we delete it

    ( cd "$dir"/$i ; rm -rf $j ) ) &

    # Make sure we don't use too many threads

    np=$((np+1))

    if test $np -eq $threads
    then
      wait
      np=0
    fi

  done < $i/sequences.txt
done

wait

rm -rf "$dir"/train "$dir"/test

if test $debug = true
then
  set +x
fi
