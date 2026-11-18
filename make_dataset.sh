# set -x

if test $# -lt 7
then
  echo \
    usage: \
    sh make_dataset.sh \
    fred_dir \
    new_dataset_name \
    new_dataset_parent_dir \
    num_images_per_sequence \
    crop \
    seed \
    threads 1>&2
  exit 1
fi

if test ! -d "$1"
then
  echo error: bad FRED directory: "$1" 1>&2
  exit 2
else
  fred="$1"
fi

if test "$2" = ""
then
  echo error: empty string given for new dataset name 1>&2
  exit 3
else
  name="$2"
fi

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

if test "$4" -lt 0
then
  echo error: bad number of images per sequence: $4 1>&2
  exit 6
else
  s=$4
fi

case "$5" in
true) crop=true ;;
false) crop=false ;;
*) echo error: crop should be \"true\" or \"false\" 1>&2
   exit 7 ;;
esac

if ! echo "$6" | awk '{
                   if ($0 !~ /^[0-9][0-9]*$/) {
                     exit 1
                   }
                 }'
then
  echo error: bad seed: "$6" 1>&2
  exit 8
else
  seed=$6
fi

if test "$7" -lt 1
then
  echo error: bad number of threads: $7 1>&2
  exit 9
else
  np=0
  threads=$7
fi

if test $crop = true
then
  module load imagemagick
fi

part=https://huggingface.co/datasets
part=$part/GabrieleMagrini/FRED/resolve/main

cd "$fred"

for i in train test
do

  while read j
  do

    # Sleep to try to avoid issues when downloading
    # a bunch of files

    ( sleep $np

    # Download a sequence and unzip it

    ( cd "$dir"/$i
    url=$part/$i/$j.zip
    while ! wget -q $url
    do
      echo wget -q $url failed, trying again
      sleep 60
    done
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
        magick \
          "$dir"/$i/$j/Event/Frames/$df \
          -crop 256x256+512+232 \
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
      'BEGIN {
        sub(/png/, "txt", lf)
        cmd = "echo '\''a\n"
        while (getline) {
          label = $7
          for (i = 8; i <= NF; i++) {
            label = label " " $i
          }
          if (label ~ /Betafpv air75/) {
            cmd = cmd 0
          } else if (label ~ /DarwinFPV cineape20/) {
            cmd = cmd 1
          } else if (label ~ /DJI Mini 2/) {
            cmd = cmd 2
          } else if (label ~ /DJI Mini 3/) {
            cmd = cmd 3
          } else if (label ~ /DJI Tello EDU/) {
            cmd = cmd 4
          }
          cmd = cmd " " ($2 + ($4 - $2) / 2) / 1280
          cmd = cmd " " ($3 + ($5 - $3) / 2) / 720
          cmd = cmd " " ($4 - $2) / 1280
          cmd = cmd " " ($5 - $3) / 720
          cmd = cmd "\n"
        }
        cmd = cmd ".\n"
        cmd = cmd "w " labels "/" lf "'\'' | ed -s"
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
          x = $2 * 1279
          y = $3 * 719
          w = $4 * 1279
          h = $5 * 719
          if (x > 767 || x < 512 || y > 487 || y < 232) next
          xmin = x - w / 2 - 512
          ymin = y - h / 2 - 232
          xmax = x + w / 2 - 512
          ymax = y + h / 2 - 232
          x = (xmin + (xmax - xmin) / 2) / 255
          y = (ymin + (ymax - ymin) / 2) / 255
          w = (xmax - xmin) / 255
          h = (ymax - ymin) / 255
          printf("%s %f %f %f %f\n", $1, $2, $3, $4, $5)
        }

        END {
          if (NR > 0) {
            printf(".\n")
            printf("w\n")
          }
        }' "$dir"/$i/$j/Event/Frames/$lf |
        ed -s "$dir"/$i/$j/Event/Frames/$lf
      fi

    done

    # We're done with the downloaded directory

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

# set +x
