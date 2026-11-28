!@descr: benchmark records in the layout of SIMPLE's reports: a header, `label : value` lines and stage times with their shares, appended per part to <dir>/<FAMILY>_BENCH_PART<p>.txt, and read back
! A record opens with `*** BENCHMARK RECORD ***`, `record family    : <family>` and `record partition : <p>`, then
! holds its lines in the order they were added, each label padded to the width of the header's labels. A stage's
! line holds its seconds and its share of the record's stage seconds. A file holds the records of one family and
! partition, one per invocation, appended; anything appended after a record (a launcher's lines) belongs to it.
module mlxf_test_bench_io
use, intrinsic :: iso_fortran_env, only: real64
use mlxf_test_defs, only: BENCH_HEADER
implicit none
private

public :: bench_record, read_bench_records

! the width of a label (that of 'record partition') and the separator
integer,          parameter :: LABEL_WIDTH = 16
character(len=*), parameter :: SEP         = ' : '
integer,          parameter :: LINE_MAX    = 4096

type :: bench_line
    character(len=:), allocatable :: label, value
    logical                       :: l_stage = .false.
    real(real64)                  :: seconds = 0._real64
end type bench_line

! one record: its family (WORKFLOW_<NAME>_<MODE>), its partition (the part) and its lines
type :: bench_record
    character(len=:), allocatable :: family
    integer                       :: partition = 0
    type(bench_line), allocatable :: lines(:)

contains

    procedure :: new
    procedure :: add
    procedure :: add_stage
    procedure :: get
    procedure :: nlines
    procedure :: file_name
    procedure :: write => write_record
end type bench_record

contains

    subroutine new( self, family, partition )
        class(bench_record), intent(inout) :: self
        character(len=*),    intent(in)    :: family
        integer,             intent(in)    :: partition
        self%family    = trim(family)
        self%partition = partition
        if( allocated(self%lines) ) deallocate(self%lines)
        allocate(self%lines(0))
    end subroutine new

    ! a line `label : value`
    subroutine add( self, label, value )
        class(bench_record), intent(inout) :: self
        character(len=*),    intent(in)    :: label, value
        type(bench_line) :: l
        l%label = trim(label)
        l%value = trim(adjustl(value))
        call append(self, l)
    end subroutine add

    ! a stage's line: its seconds, and its share of the stage seconds when the record is written
    subroutine add_stage( self, label, seconds )
        class(bench_record), intent(inout) :: self
        character(len=*),    intent(in)    :: label
        real(real64),        intent(in)    :: seconds
        type(bench_line) :: l
        l%label   = trim(label)
        l%value   = ''
        l%l_stage = .true.
        l%seconds = seconds
        call append(self, l)
    end subroutine add_stage

    subroutine append( self, l )
        class(bench_record), intent(inout) :: self
        type(bench_line),    intent(in)    :: l
        type(bench_line), allocatable :: tmp(:)
        integer                       :: n, i
        if( .not. allocated(self%lines) ) allocate(self%lines(0))
        n = size(self%lines)
        allocate(tmp(n + 1))
        do i = 1, n
            tmp(i) = self%lines(i)
        end do
        tmp(n + 1) = l
        call move_alloc(tmp, self%lines)
    end subroutine append

    ! the value of the first line of the label ('' when none); a stage's value is its written text
    function get( self, label ) result(v)
        class(bench_record), intent(in) :: self
        character(len=*),    intent(in) :: label
        character(len=:), allocatable :: v
        integer                       :: i
        v = ''
        if( .not. allocated(self%lines) ) return
        do i = 1, size(self%lines)
            if( self%lines(i)%label == trim(label) )then
                v = line_value(self, i)
                return
            endif
        end do
    end function get

    pure integer function nlines( self )
        class(bench_record), intent(in) :: self
        nlines = 0
        if( allocated(self%lines) ) nlines = size(self%lines)
    end function nlines

    ! <FAMILY>_BENCH_PART<p>.txt
    function file_name( self ) result(f)
        class(bench_record), intent(in) :: self
        character(len=:), allocatable :: f
        f = self%family//'_BENCH_PART'//itoa(self%partition)//'.txt'
    end function file_name

    function line_value( self, i ) result(v)
        class(bench_record), intent(in) :: self
        integer,             intent(in) :: i
        character(len=:), allocatable :: v
        real(real64)                  :: total
        character(len=64)             :: b
        integer                       :: j
        if( .not. self%lines(i)%l_stage )then
            v = self%lines(i)%value
            return
        endif
        total = 0._real64
        do j = 1, size(self%lines)
            if( self%lines(j)%l_stage ) total = total + self%lines(j)%seconds
        end do
        if( total > 0._real64 )then
            write(b, '(es14.6,a,f6.2,a)') self%lines(i)%seconds, ' s (', 100._real64 * self%lines(i)%seconds / total, &
                &' %)'
        else
            write(b, '(es14.6,a)') self%lines(i)%seconds, ' s'
        endif
        v = trim(adjustl(b))
    end function line_value

    ! appends the record to dir/<file_name>; status 0, else the iostat of the failed open or write
    subroutine write_record( self, dir, status )
        class(bench_record), intent(in)  :: self
        character(len=*),    intent(in)  :: dir
        integer,             intent(out) :: status
        integer :: u, i
        open(newunit=u, file=trim(dir)//'/'//self%file_name(), position='append', action='write', status='unknown', &
            &iostat=status)
        if( status /= 0 ) return
        write(u, '(a)', iostat=status) BENCH_HEADER
        if( status == 0 ) write(u, '(a)', iostat=status) labelled('record family', self%family)
        if( status == 0 ) write(u, '(a)', iostat=status) labelled('record partition', itoa(self%partition))
        do i = 1, self%nlines()
            if( status /= 0 ) exit
            write(u, '(a)', iostat=status) labelled(self%lines(i)%label, line_value(self, i))
        end do
        close(u)
    end subroutine write_record

    pure function labelled( label, value ) result(s)
        character(len=*), intent(in) :: label, value
        character(len=:), allocatable :: s
        s = label
        if( len(s) < LABEL_WIDTH ) s = s//repeat(' ', LABEL_WIDTH - len(s))
        s = s//SEP//value
    end function labelled

    ! every record of a file, in order: a header line opens one, its next two lines name its family and partition,
    ! every later `label : value` line up to the next header is one of its lines; msg is empty on success
    subroutine read_bench_records( path, recs, msg )
        character(len=*),                intent(in)  :: path
        type(bench_record), allocatable, intent(out) :: recs(:)
        character(len=:),   allocatable, intent(out) :: msg
        type(bench_record), allocatable :: tmp(:)
        character(len=LINE_MAX)         :: line
        character(len=:), allocatable   :: label, value
        integer                         :: u, ios, n, i, k, ip
        msg = ''
        allocate(recs(0))
        open(newunit=u, file=path, action='read', status='old', iostat=ios)
        if( ios /= 0 )then
            msg = 'read_bench_records: cannot open '//path
            return
        endif
        n = 0
        do
            read(u, '(a)', iostat=ios) line
            if( ios /= 0 ) exit
            if( trim(line) == BENCH_HEADER )then
                allocate(tmp(n + 1))
                do i = 1, n
                    tmp(i) = recs(i)
                end do
                call move_alloc(tmp, recs)
                n = n + 1
                allocate(recs(n)%lines(0))
                cycle
            endif
            k = index(line, SEP)
            if( k == 0 .or. n == 0 ) cycle
            label = trim(adjustl(line(1:k - 1)))
            value = trim(adjustl(line(k + len(SEP):)))
            select case( label )
                case( 'record family' )
                    recs(n)%family = value
                case( 'record partition' )
                    read(value, *, iostat=ios) ip
                    if( ios /= 0 )then
                        msg = 'read_bench_records: a partition that is not an integer: '//value
                        exit
                    endif
                    recs(n)%partition = ip
                case default
                    call recs(n)%add(label, value)
            end select
        end do
        close(u)
    end subroutine read_bench_records

    pure function itoa( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa

end module mlxf_test_bench_io
